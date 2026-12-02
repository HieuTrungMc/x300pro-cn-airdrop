PKG=com.google.android.mosey
COMP=$PKG/.ExternalSharingService
GMS=/data/user/0/com.google.android.gms
INFO=/data/user/0/$PKG/files/phenotype_storage_info/shared/storage-info.pb
FLAG=$M/bin/mosey_flag_view

app_pid() {
    local p
    for p in $(pidof "$PKG"); do
        [ "$(tr '\0' '\n' < "/proc/$p/cmdline" | head -1)" = "$PKG" ] || continue
        case "$(cat "/proc/$p/attr/current")" in
            u:r:mosey_app:s0|u:r:mosey_app:s0:*) echo "$p"; return 0 ;;
        esac
    done
    return 1
}
stop_app() {
    local p i
    p=$(app_pid) || return 0
    # End the process holding the previous snapshot without changing PM's stopped bit.
    kill -KILL "$p" || [ ! -d "/proc/$p" ] || return 1
    # attach_view must not find the dying process.
    i=0; while [ -d "/proc/$p" ] && [ "$i" -lt 50 ]; do "$BB" usleep 100000; i=$((i+1)); done
    [ ! -d "/proc/$p" ]
}
flag_ns() {
    "$BB" nsenter -t "$1" -m -- "/proc/1/root$BB" sh "/proc/1/root$M/flag-ns.sh" "$2" "$3" "$4" "$5"
}
flag_holders() {
    # File roots in mountinfo identify our tmpfs-backed binds even under /data_mirror.
    grep -El ' /mosey-native-v99/flags/[0-9a-f]+\.pb ' /proc/[0-9]*/mountinfo 2>/dev/null
}
flags_down() {
    local file p rc=0
    # Holders may keep hidden (unreachable) binds until they exit; clean removes every visible one.
    for file in $(flag_holders); do
        p=${file#/proc/}; p=${p%/mountinfo}
        [ ! -d "/proc/$p" ] || flag_ns "$p" clean '' '' '' || rc=1
    done
    [ "$rc" = 0 ] && rm -f "$R/flag.active" "$R/flags/"*.pb
}
app_view() {
    local p=$1 rel=$2 view=$3 pkg target
    for pkg in /data/user/0/com.google.android.gms /data/data/com.google.android.gms /data_mirror/data_ce/null/0/com.google.android.gms; do
        target=/proc/$p/root$pkg/$rel
        [ "$target" -ef "$view" ] || continue
        "$FLAG" check < "$target"
        return
    done
    return 1
}
# Android 17 app-data isolation re-binds GMS's data directory inside every new app process, so
# binds made in zygote's namespace never reach Mosey. Attach the view to the new process once its
# isolation mounts exist; Mosey's code (and its first flag read) starts ~100 ms later.
# ponytail: polling race, measured 120 ms margin; a pidfd/ptrace hold if it ever loses.
attach_view() {
    local i=0 p
    while [ "$i" -lt 6000 ]; do
        for p in $(pidof "$PKG"); do
            grep -q ' /data/data/com.google.android.gms ' "/proc/$p/mountinfo" 2>/dev/null || continue
            "$BB" nsenter -t "$p" -m -- "/proc/1/root$BB" mount -o bind "$1" "/data/data/com.google.android.gms/$2"
            return
        done
        "$BB" usleep 500; i=$((i+1))
    done
    return 1
}
flags_up() {
    local rel target hash src label owner perms original p i a result
    rel=$("$FLAG" path < "$INFO") || return 1
    target=$GMS/$rel
    [ -f "$target" ] && [ ! -L "$target" ] || return 1
    hash=$(digest "$target"); [ "${#hash}" = 64 ] || return 1
    src=$R/flags/$hash.pb
    p=$(app_pid)
    if [ -n "$p" ] && [ "$(cat "$R/flag.active" 2>/dev/null)" = "$p $hash" ] &&
       app_view "$p" "$rel" "$src" >/dev/null; then return 0; fi
    # A GMS refresh or a new app process needs a fresh view. GMS remains the writer.
    stop_app && flags_down && mkdir -p "$R/flags" || return 1
    original=$(stat -c %d:%i "$target") && owner=$(stat -c %u:%g "$target") &&
    perms=$(stat -c %a "$target") && label=$(file_label "$target") &&
    "$FLAG" patch < "$target" > "$src" && "$FLAG" check < "$src" &&
    [ "$(digest "$target")" = "$hash" ] && chown "$owner" "$src" && chmod "$perms" "$src" &&
    /system/bin/chcon "$label" "$src" || return 1
    result=1
    attach_view "$src" "$rel" & a=$!
    if via_pipe /system/bin/cmd deviceidle tempwhitelist -u 0 -d 19000 "$PKG" &&
       via_pipe timeout 10 /system/bin/am startservice --user 0 -n "$COMP" && wait "$a"; then
        i=0
        while [ "$i" -lt 8 ]; do
            p=$(app_pid)
            if [ -n "$p" ] && app_view "$p" "$rel" "$src"; then result=0; break; fi
            sleep 1; i=$((i+1))
        done
    else
        kill "$a" 2>/dev/null
    fi
    if [ "$result" = 0 ] && [ ! "$target" -ef "$src" ] && app_view "$p" "$rel" "$src"; then
        printf '%s %s\n' "$p" "$hash" > "$R/flag.active"
    else
        flags_down
        return 1
    fi
}
