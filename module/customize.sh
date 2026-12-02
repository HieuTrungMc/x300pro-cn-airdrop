# KernelSU extracts before sourcing this file, and normalizes modes during install.
(cd "$MODPATH" && sha256sum -c payload.sha256) || abort "Payload digest mismatch"
chmod 0755 "$MODPATH"/*.sh "$MODPATH"/bin/* || abort "helper modes"
set_perm_recursive "$MODPATH/system" 0 0 0755 0644 u:object_r:system_file:s0
set_perm "$MODPATH/system/system_ext/bin/mosey_server" 0 2000 0755 u:object_r:mosey_server_exec:s0
set_perm "$MODPATH/system/system_ext/lib64/libmosey_daemon_ffi.so" 0 0 0644 u:object_r:system_lib_file:s0
live=/data/adb/modules/mosey_native_cn
mkdir -p "$MODPATH/state" && chmod 0700 "$MODPATH/state" || abort "state directory"
# Carry the owner's switch and our PM restore record across an in-place update.
if [ -f "$live/apple_sharing" ]; then
    case "$(cat "$live/apple_sharing")" in
        on|off) cp "$live/apple_sharing" "$MODPATH/apple_sharing" || abort "Apple switch" ;;
    esac
fi
for leaf in grants provider.before quickshare.opened; do
    [ ! -f "$live/state/$leaf" ] || cp "$live/state/$leaf" "$MODPATH/state/$leaf" || abort "package state"
done
ui_print "- Native Wonder on OS7. Apple switch defaults to ON."
