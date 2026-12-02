#!/system/bin/sh
BB=/data/adb/ksu/bin/busybox
export ASH_STANDALONE=1
exec "$BB" nsenter -t 1 -m -n -- "$BB" sh /data/adb/modules/mosey_native_cn/native.sh "$@"
