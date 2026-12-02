#!/system/bin/sh
# All callers enter PID 1's mount and network namespaces through entry.sh.
umask 077
M=/data/adb/modules/mosey_native_cn
BB=/data/adb/ksu/bin/busybox
R=/dev/mosey-native-v99
SERVER=/system_ext/bin/mosey_server
FFI=/system_ext/lib64/libmosey_daemon_ffi.so
LOG=$M/native.log
mkdir -p "$R" "$M/state" && chmod 0700 "$R" "$M/state" || exit 1
digest() { sha256sum "$1" | awk '{print $1}'; }
file_label() { /system/bin/ls -Zd "$1" | awk '{print $1}'; }
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
. "$M/vintf.sh"
. "$M/radio.sh"
. "$M/flags.sh"
. "$M/package.sh"

enabled() { [ ! -e "$M/apple_sharing" ] || [ "$(cat "$M/apple_sharing")" = on ]; }
allowed() { [ ! -e "$R/paused" ] && [ ! -e "$M/disable" ] && [ ! -e "$M/remove" ]; }
registered() { /system/bin/service check "$SERVICE" | grep -q ': found$'; }
pid_start() { awk '{print $22}' "/proc/$1/stat" 2>/dev/null; }
held_pid() {
    local p start
    read -r p start < "$R/server.pid" 2>/dev/null || return 1
    case "$p:$start" in *[!0-9:]*|:*|*:) return 1 ;; esac
    [ "$(pid_start "$p")" = "$start" ] && { [ "/proc/$p/exe" -ef "$SERVER" ] || [ "/proc/$p/exe" -ef "$M/bin/mosey_launch" ]; } &&
    echo "$p"
}
identity() {
    [ "/proc/$1/exe" -ef "$SERVER" ] && [ "$(cat "/proc/$1/attr/current")" = u:r:mosey_server:s0 ] &&
    awk '
        /^(Uid|Gid):/ {if(NF!=5||$2!=1000||$3!=1000||$4!=1000||$5!=1000)bad=1; ids++}
        /^Groups:/ {if(NF!=2||$2!=3003)bad=1; groups++}
        /^Cap(Inh|Prm|Eff|Bnd|Amb):/ {if($2!="0000000000003000")bad=1; caps++}
        END {exit (bad || ids!=2 || groups!=1 || caps!=5)}
    ' "/proc/$1/status"
}
stop_server() {
    local p i
    if [ -f "$R/server.pid" ]; then
        p=$(held_pid) || p=
        if [ -n "$p" ]; then
            kill -TERM "$p" 2>/dev/null || :
            i=0
            while [ "$i" -lt 4 ] && held_pid >/dev/null; do sleep 1; i=$((i+1)); done
            if held_pid >/dev/null; then kill -KILL "$p" || return 1; sleep 1; fi
            if held_pid >/dev/null; then return 1; fi
        fi
        rm -f "$R/server.pid"
    fi
}
start_server() {
    local p start i
    if [ -f "$R/server.pid" ] && p=$(held_pid); then
        identity "$p" && registered && return 0
        stop_server || return 1
    fi
    if registered || pidof mosey_server >/dev/null; then echo "Foreign or untracked mosey_server"; return 1; fi
    [ "$(file_label "$SERVER")" = u:object_r:mosey_server_exec:s0 ] &&
    [ "$(digest "$SERVER")" = a5513681f8de8e23c65c8d5d441f6042751e6aad35b4a8216b7b841438f2d963 ] &&
    [ "$(digest "$FFI")" = 7de30b96a0a413eb6348860e76fb2032edf7f350658857bea3c2862b666dd9e7 ] || return 1
    "$M/bin/mosey_launch" 8>&- 9>&- </dev/null >> "$LOG" 2>&1 &
    p=$!
    start=$(pid_start "$p")
    [ -n "$start" ] || return 1
    printf '%s %s\n' "$p" "$start" > "$R/server.pid" || { kill "$p"; return 1; }
    i=0
    while [ "$i" -lt 8 ] && [ "$(pid_start "$p")" = "$start" ]; do
        if identity "$p" && registered; then log "registered pid=$p uid=1000 caps=3000"; return 0; fi
        sleep 1; i=$((i+1))
    done
    stop_server
    return 1
}
# Quick Share only offers Apple targets while Mosey's provider service runs. Android stops a
# background-started service once the uid idles; the device-idle allowlist exempts it.
idle_up() {
    [ -e "$M/state/idle.added" ] && return 0
    via_pipe /system/bin/cmd deviceidle whitelist | grep -q ",$PKG," && return 0
    via_pipe /system/bin/cmd deviceidle whitelist "+$PKG" >/dev/null && touch "$M/state/idle.added"
}
idle_down() {
    [ -e "$M/state/idle.added" ] || return 0
    via_pipe /system/bin/cmd deviceidle whitelist "-$PKG" >/dev/null && rm -f "$M/state/idle.added"
}
# A started service holds its process above the freezer cutoff only for 30 min after its last start
# (AOSP MAX_SERVICE_INACTIVITY); a frozen Mosey ignores GMS, so receive never advertises. Restart it
# every 10 min.
provider_up() {
    local last
    last=$(stat -c %Y "$R/provider.started" 2>/dev/null) || last=0
    /system/bin/dumpsys activity services "$PKG" 2>/dev/null | grep -q 'ServiceRecord{.*ExternalSharingService' &&
    [ $(($(date +%s) - last)) -lt 600 ] && return 0
    via_pipe /system/bin/am startservice --user 0 -n "$COMP" >/dev/null && touch "$R/provider.started"
}
# Mosey drops a same-band STA but cannot block autojoin (MANAGE_WIFI_NETWORK_SELECTION is not
# grantable here); autojoin scans then pull the radio off the AirDrop channel mid-transfer.
# Hold scanning off while the Wonder session interface exists.
scan_guard() {
    if [ -e /sys/class/net/wonder0 ]; then
        [ -e "$R/scan.off" ] || { via_pipe /system/bin/cmd wifi enable-scanning disabled >/dev/null && touch "$R/scan.off"; }
    else
        scan_on
    fi
}
scan_on() {
    [ -e "$R/scan.off" ] || return 0
    via_pipe /system/bin/cmd wifi enable-scanning enabled >/dev/null && rm -f "$R/scan.off"
}
# OS7 Gallery AI edits append a C2PA block ~2 s after MediaStore records the file size; Quick Share
# then sends the stale size and Mosey's archive writer aborts ("write past end of STORED entry").
# Re-index new camera files once the folder has been quiet for 5 s.
media_guard() {
    local d=/data/media/0/DCIM/Camera m f
    m=$(stat -c %Y "$d" 2>/dev/null) || return 0
    [ "$m" != "$(cat "$R/media.dir" 2>/dev/null)" ] || return 0
    [ -e "$R/media.stamp" ] || { touch "$R/media.stamp"; echo "$m" > "$R/media.dir"; return 0; }
    [ $(($(date +%s) - m)) -ge 5 ] || return 0
    for f in $(find "$d" -maxdepth 1 -type f -newer "$R/media.stamp"); do
        via_pipe /system/bin/content call --uri content://media --method scan_file \
            --arg "/storage/emulated/0/DCIM/Camera/${f##*/}" >/dev/null
    done
    touch "$R/media.stamp"; echo "$m" > "$R/media.dir"
}
# Between full ticks, react only to what needs seconds, using shell builtins (no forks): a replaced
# Mosey process (needs a fresh flag view), the Wonder session interface (scan guard) and a changed
# camera folder (media guard). Any change makes the caller run a full tick.
quick() {
    local p rest
    [ ! -e "$R/off" ] || return 0
    read -r p rest < "$R/flag.active" 2>/dev/null && [ -d "/proc/$p" ] || return 1
    if [ -e /sys/class/net/wonder0 ]; then [ -e "$R/scan.off" ] || return 1
    else [ ! -e "$R/scan.off" ] || return 1; fi
    [ ! /data/media/0/DCIM/Camera -nt "$R/media.stamp" ]
}
sharing_down() {
    local rc=0
    scan_on || rc=1
    idle_down || rc=1
    stop_server || rc=1
    if [ -f "$R/flag.active" ] || [ -d "$R/flags" ]; then
        stop_app || rc=1
        flags_down || rc=1
    fi
    if [ "${1-off}" = off ] && [ -e "$R/package.ready" ]; then
        via_pipe /system/bin/pm disable --user 0 "$COMP" && rm -f "$R/package.ready" || rc=1
    fi
    return "$rc"
}
teardown() {
    local rc=0
    sharing_down teardown || rc=1
    if pidof mosey_server >/dev/null; then rc=1; else detach || rc=1; fi
    vintf_down || rc=1
    if [ "$1" = remove ]; then
        if [ -f "$M/state/provider.before" ] && ! /system/bin/service check package | grep -q ': found$'; then
            # ksud may prune after stopping the framework and delete M as soon as this hook exits.
            # Keep the small restore record in RAM until PackageManager returns.
            defer_package_restore || rc=1
        else
            restore_package || rc=1
        fi
    fi
    return "$rc"
}
tick() {
    local wifi
    [ "$(/system/bin/getprop sys.boot_completed)" = 1 ] || return 0
    if [ ! -e "$R/grants.checked" ]; then
        prepare_package || { echo "privileged package setup failed"; return 1; }
    fi
    # Quick Share itself stays unlocked whatever the Apple switch says.
    [ -e "$R/gms.checked" ] || gms_up
    gms_first_open || echo "Quick Share first open failed"
    if ! enabled; then
        if [ ! -e "$R/off" ]; then sharing_down && touch "$R/off" || return 1; fi
        return 0
    fi
    rm -f "$R/off"
    scan_guard || echo "Wi-Fi scan guard failed"
    if ! bound || [ ! -e "$R/radio.checked" ]; then
        wifi=$(/system/bin/cmd wifi status 2>/dev/null)
        printf '%s\n' "$wifi" | grep -Eiq '^Wi-?Fi is enabled' || return 0
        [ -e /sys/class/net/wondertap0 ] || return 0
        attach || { echo "stock radio identity/probe failed"; return 1; }
        touch "$R/radio.checked" || return 1
        log "stock Wonder handoff ready"
    fi
    [ -e "$R/vintf.active" ] || vintf_up || { echo "VINTF setup failed"; return 1; }
    start_server || { echo "server exec, identity or registration failed"; return 1; }
    [ -f "$INFO" ] || return 0   # CE storage becomes available after the first user unlock.
    if [ ! -e "$R/package.ready" ]; then
        via_pipe /system/bin/pm enable --user 0 "$COMP" && touch "$R/package.ready" || return 1
    fi
    idle_up || { echo "device-idle allowlist failed"; return 1; }
    flags_up || { echo "flag view failed"; return 1; }
    provider_up || { echo "provider service start failed"; return 1; }
    media_guard
}
exec 9>"$R/control.lock" || exit 1
case "$1" in
    mount)
        flock -x 9 || exit 1
        touch "$R/paused" || exit 1
        rm -f "$R/package.ready" "$R/grants.checked" "$R/gms.checked" "$R/off" "$R/radio.checked"
        [ ! -s "$LOG" ] || mv -f "$LOG" "$LOG.previous"
        (cd "$M" && sha256sum -cs payload.sha256) || { log "installed payload digest mismatch"; exit 1; }
        rm -f "$R/paused"
        unlock_quick_share >> "$LOG" 2>&1 || log "Quick Share unlock failed"
        vintf_up >> "$LOG" 2>&1 || { log "early VINTF setup deferred to boot"; exit 1; }
        ;;
    watch)
        exec 8>"$R/watch.lock"; flock -n 8 || exit 0
        full=0
        while allowed; do
            rc=0
            # A full tick forks ~15 helpers (~170 ms CPU); run it about once a minute and in
            # between only the fork-free quick check.
            # ponytail: a dead mosey_server is now noticed within ~60 s instead of 4 s.
            if [ "$full" -gt 0 ] && quick; then
                full=$((full-1))
            else
                flock -x 9 || exit 1
                if allowed; then tick >> "$LOG" 2>&1 || rc=$?; fi
                flock -u 9
                if [ "$rc" = 0 ]; then full=14; else full=0; log "retry in 20 seconds"; fi
            fi
            if [ "$rc" = 0 ]; then delay=4; else delay=20; fi
            while [ "$delay" -gt 0 ] && allowed; do sleep 4; delay=$((delay-4)); done
        done
        # Manager removal can be marked while the framework is still running.
        if [ ! -e "$R/paused" ]; then
            flock -x 9 || exit 1
            if [ -e "$M/remove" ]; then teardown remove; else teardown pause; fi >> "$LOG" 2>&1
        fi
        ;;
    toggle)
        flock -x 9 && allowed || exit 1
        if enabled; then state=off; else state=on; fi
        echo "$state" > "$M/apple_sharing.tmp" && mv -f "$M/apple_sharing.tmp" "$M/apple_sharing" || exit 1
        if [ "$state" = off ]; then
            sharing_down >> "$LOG" 2>&1 && touch "$R/off" || { echo "OFF requested; cleanup incomplete. See native.log."; exit 1; }
        else
            rm -f "$R/off"
        fi
        echo "Apple sharing $state"
        [ "$state" = on ] || exit 0
        # The supervisor needs the lock to bring everything up; report once it has (or after 30 s).
        flock -u 9
        i=0; until { bound && registered && [ -n "$(app_pid)" ] && [ -f "$R/flag.active" ]; } || [ "$i" -ge 30 ]; do sleep 1; i=$((i+1)); done
        bad=0
        if bound; then echo "✓ Wonder radio attached"; else echo "✗ Wonder radio not attached (is Wi-Fi on?)"; bad=1; fi
        if registered; then echo "✓ mosey_server running"; else echo "✗ mosey_server not running"; bad=1; fi
        if [ -n "$(app_pid)" ] && [ -f "$R/flag.active" ]; then echo "✓ Quick Share extension ready"; else echo "✗ Quick Share extension not ready"; bad=1; fi
        if via_pipe /system/bin/pm list features | grep -qx 'feature:cn.google.services'; then echo "✗ Quick Share locked by CN firmware (reboot needed)"; bad=1; else echo "✓ Quick Share unlocked"; fi
        if [ "$bad" = 0 ]; then echo "Ready: share to Apple devices from Quick Share."; else echo "Not ready. See $LOG"; fi
        ;;
    pause|remove)
        touch "$R/paused" || exit 1
        flock -x 9 || exit 1
        teardown "$1" >> "$LOG" 2>&1 || { echo "Quick Share extension cleanup incomplete; see native.log"; exit 1; }
        flock -u 9
        # KernelSU's busybox flock has no -w; the supervisor notices the pause within 4 s.
        i=0
        until flock -n "$R/watch.lock" true; do
            [ "$i" -lt 10 ] || { echo "Previous supervisor still running"; exit 1; }
            sleep 1; i=$((i+1))
        done
        log "cleanup $1 complete"
        ;;
    status)
        flock -s 9 || exit 1
        if enabled; then echo 'Apple sharing ON'; else echo 'Apple sharing OFF'; fi
        "$M/bin/service_declaration_probe"
        if [ -f "$R/server.pid" ]; then p=$(held_pid) && identity "$p" && echo "mosey_server pid=$p identity=verified" || exit 1; fi
        if [ -f "$R/flag.active" ]; then
            read -r p hash < "$R/flag.active"
            [ "$(app_pid)" = "$p" ] && rel=$("$FLAG" path < "$INFO") &&
            [ "$(digest "$GMS/$rel")" = "$hash" ] && app_view "$p" "$rel" "$R/flags/$hash.pb" || exit 1
        fi
        ;;
    *) exit 2 ;;
esac
