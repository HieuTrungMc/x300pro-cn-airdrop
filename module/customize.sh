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
# Install Quick Share extension 1.0.980159239 (60715), the build mosey_rxfix targets, unless the phone
# has it or newer. Android keeps it as an update once Mountify adds our older system copy.
qs=$(/system/bin/pm list packages --show-versioncode com.google.android.mosey 2>/dev/null </dev/null |
    sed -n 's/^package:com\.google\.android\.mosey versionCode:\([0-9]*\)$/\1/p')
if [ "${qs:-0}" -gt 60715 ]; then
    ui_print "! Quick Share extension $qs is newer than 1.0.980159239; mosey_rxfix won't work on it"
elif [ "${qs:-0}" -eq 60715 ]; then
    ui_print "- Quick Share extension 1.0.980159239 already installed"
else
    # system_server can read /data/local/tmp, not the module folder.
    tmp=/data/local/tmp/x300pro-quickshare
    rm -rf "$tmp" && mkdir "$tmp" && cp "$MODPATH"/quickshare/*.apk "$tmp"/ && chmod 0644 "$tmp"/*.apk &&
    out=$(/system/bin/pm install -r "$tmp"/*.apk 2>&1 </dev/null)
    case "$out" in
        *Success*) ui_print "- Installed Quick Share extension 1.0.980159239" ;;
        *) ui_print "! Quick Share extension install failed, install it yourself: $out" ;;
    esac
    rm -rf "$tmp"
fi
rm -rf "$MODPATH/quickshare"
ui_print "- Native Wonder on OS7. Apple switch defaults to ON."
