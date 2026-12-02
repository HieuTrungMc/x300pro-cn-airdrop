# system_server cannot write the system_file-labelled native.log (pm/am then fail with
# "Failed transaction"), so framework commands hand it a pipe instead of the log fd.
via_pipe() { local o rc; o=$("$@" 2>&1 </dev/null); rc=$?; [ -z "$o" ] || printf '%s\n' "$o"; return "$rc"; }
# Dump only the active package. The lower version also appears under Hidden system packages.
package_dump() {
    /system/bin/dumpsys package "$PKG" | awk -v pkg="$PKG" '
        /^Packages:$/ {section=1; next}
        /^[^ ]/ {section=0}
        section && /^  Package \[/ {active=index($0,"Package [" pkg "]")!=0}
        active && section {print}
    '
}
component_state() {
    awk '
        /^    User [0-9]+:/ {user=($2=="0:"); list=""}
        user && /^      [^ ]/ {list=""}
        user && /enabledComponents:$/ {list="enable"}
        user && /disabledComponents:$/ {list="disable"}
        user && $1=="com.google.android.mosey.ExternalSharingService" {found=list}
        END {print (found==""?"default-state":found)}
    '
}
permission_granted() {
    awk -v p="android.permission.$1:" '
        /^    install permissions:/ {section=1}
        /^    User [0-9]+:/ {user=($2=="0:"); section=0}
        /^      runtime permissions:/ {section=user}
        section && $1==p && $2 ~ /^granted=true(,|$)/ {ok=1}
        END{exit !ok}
    '
}
prepare_package() {
    local data perm before
    data=$(package_dump)
    printf '%s\n' "$data" | grep -Eq 'private(Pkg)?Flags=.*PRIVILEGED' || { echo "Mosey not privileged after package scan"; return 1; }
    if [ ! -f "$M/state/provider.before" ]; then
        before=$(printf '%s\n' "$data" | component_state) || return 1
        echo "$before" > "$M/state/provider.tmp" && mv "$M/state/provider.tmp" "$M/state/provider.before" || return 1
    fi
    for perm in NETWORK_FACTORY ACCESS_COARSE_LOCATION ACCESS_FINE_LOCATION ACCESS_BACKGROUND_LOCATION NEARBY_WIFI_DEVICES BLUETOOTH_SCAN BLUETOOTH_ADVERTISE BLUETOOTH_CONNECT ACCESS_MEDIA_LOCATION ACCESS_LOCAL_NETWORK; do
        printf '%s\n' "$data" | grep -qx "      android.permission.$perm" || continue
        printf '%s\n' "$data" | permission_granted "$perm" && continue
        if ! via_pipe /system/bin/pm grant --user 0 "$PKG" "android.permission.$perm"; then
            log "PM grant failed: $perm"
            continue
        fi
        data=$(package_dump)
        if printf '%s\n' "$data" | permission_granted "$perm"; then
            grep -qx "$perm" "$M/state/grants" 2>/dev/null || echo "$perm" >> "$M/state/grants" || return 1
        else
            log "PM did not report granted: $perm"
        fi
    done
    touch "$R/grants.checked"
}
# Quick Share unlock (from cn-gms-unlock-v2). CN firmware declares cn.google.services (and
# services_updater, absent on global firmware), which makes GMS hide Quick Share. Runs before
# zygote: bind a copy of the stock list without them. cn-gms binds its own copy earlier
# (post-fs-data), and a soft reboot keeps ours, so then there is nothing left to remove.
FEATURES=/product/etc/sysconfig/cn_feature.xml
CN_TAGS='<feature name= *"(cn\.google\.services|com\.google\.android\.feature\.services_updater)"'
unlock_quick_share() {
    local copy=$R/cn_feature.xml
    grep -Eq "$CN_TAGS" "$FEATURES" 2>/dev/null || return 0
    grep -Ev "$CN_TAGS" "$FEATURES" > "$copy" && grep -q '</config>' "$copy" &&
    chmod 0644 "$copy" && /system/bin/chcon u:object_r:system_file:s0 "$copy" &&
    mount -o bind "$copy" "$FEATURES" && mount -o remount,bind,ro "$FEATURES" || return 1
    touch "$R/unlocked"
    log "Quick Share unlocked: cn.google.services hidden"
}
# vivo grants GMS BLUETOOTH_SCAN/CONNECT but not BLUETOOTH_ADVERTISE; Quick Share crashes on send
# without it. Not revoked on removal: other unlock modules rely on the same grants.
gms_up() {
    local data perm
    data=$(PKG=com.google.android.gms; package_dump)
    for perm in BLUETOOTH_ADVERTISE UWB_RANGING; do
        printf '%s\n' "$data" | grep -qx "      android.permission.$perm" || continue
        printf '%s\n' "$data" | permission_granted "$perm" && continue
        via_pipe /system/bin/pm grant --user 0 com.google.android.gms "android.permission.$perm" || log "GMS grant failed: $perm"
    done
    touch "$R/gms.checked"
}
# cn-gms opens Quick Share once after the first unlocked boot; do the same when we did the unlock.
gms_first_open() {
    [ -e "$R/unlocked" ] && [ ! -e "$M/state/quickshare.opened" ] || return 0
    [ "$(/system/bin/getprop sys.user.0.ce_available)" = true ] || return 0
    via_pipe /system/bin/am start --user 0 -n com.google.android.gms/.nearby.sharing.unified.UnifiedActivity >/dev/null &&
    touch "$M/state/quickshare.opened"
}
restore_package() {
    local perm action data
    [ -f "$M/state/provider.before" ] || return 0
    data=$(package_dump); [ -n "$data" ] || return 1
    if [ -f "$M/state/grants" ]; then
        for perm in $(cat "$M/state/grants"); do
            printf '%s\n' "$data" | permission_granted "$perm" || continue
            via_pipe /system/bin/pm revoke --user 0 "$PKG" "android.permission.$perm" || return 1
        done
    fi
    action=$(cat "$M/state/provider.before")
    case "$action" in enable|disable|default-state) ;; *) return 1 ;; esac
    via_pipe /system/bin/pm "$action" --user 0 "$COMP" && rm -f "$M/state/provider.before" "$M/state/grants" "$R/package.ready"
}
defer_package_restore() {
    local dir=$R/restore
    mkdir -p "$dir/state" && cp "$M/package.sh" "$dir/package.sh" &&
    cp "$M/state/provider.before" "$dir/state/provider.before" || return 1
    [ ! -e "$M/state/grants" ] || cp "$M/state/grants" "$dir/state/grants" || return 1
    "$BB" setsid "$BB" sh -c '
        M=$1; R=$2; PKG=com.google.android.mosey; COMP=$PKG/.ExternalSharingService
        exec 7>"$M/lock"; flock -n 7 || exit 0
        . "$M/package.sh"
        until [ "$(/system/bin/getprop sys.boot_completed)" = 1 ] && [ -n "$(package_dump)" ]; do sleep 3; done
        restore_package || { /system/bin/log -t MoseyNative "PM restore failed; see $M/log"; exit 1; }
        /system/bin/log -t MoseyNative "PM state restored after prune"
        rm -f "$M/package.sh" "$M/log" "$M/lock"; rmdir "$M/state" "$M"
    ' sh "$dir" "$R" 8>&- 9>&- </dev/null >> "$dir/log" 2>&1 &
}
