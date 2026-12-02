#!/system/bin/sh
# Runs in the selected mount namespace as KernelSU root. Only the three aliases
# of Mosey's user-0 GMS snapshot can acquire a view.
set -eu
R=/dev/mosey-native-v99
case "$1" in
    bind)
        [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]
        rel=$2; hash=$3; original=$4
        # Same tmpfs inode as PID 1's copy, but this namespace's mount: the kernel rejects
        # bind sources reached through another namespace (/proc/1/root) with EINVAL.
        src=$R/flags/$hash.pb
        for pkg in /data/user/0/com.google.android.gms /data/data/com.google.android.gms /data_mirror/data_ce/null/0/com.google.android.gms; do
            target=$pkg/$rel
            [ -f "$target" ] || continue
            [ ! "$target" -ef "$src" ] || continue
            [ "$(stat -c %d:%i "$target")" = "$original" ]
            mount -o bind "$src" "$target"
            mount -o remount,bind,ro,nosuid,nodev,noexec "$target"
        done
        [ "/data/user/0/com.google.android.gms/$rel" -ef "$src" ]
        ;;
    clean)
        # Only remove a visible top mount backed by one of our exact source inodes.
        rows=$(awk '$4 ~ /^\/mosey-native-v99\/flags\/[a-f0-9]+\.pb$/ {print $4, $5}' /proc/self/mountinfo)
        while read -r root target; do
            [ -n "$root" ] || continue
            case "$target" in */QheAx_hRQRlcc32GD8w5vA==.pb) ;; *) exit 1 ;; esac
            # A bind hidden under Android 17 app-data isolation is unreachable and dies with its process.
            [ "$target" -ef "/proc/1/root/dev$root" ] || continue
            umount "$target"
        done <<EOF
$rows
EOF
        ;;
    *) exit 2 ;;
esac
