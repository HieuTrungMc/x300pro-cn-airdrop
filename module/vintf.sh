APEX=/apex/apex-info-list.xml
VINTF=/system_ext/etc/vintf/manifest
FRAGMENT=manifest_mosey.xml
SERVICE=com.google.android.moseyservice.IMoseyService/default
apex_copy=$R/apex-info-list.xml

same_file() { [ -e "$1" ] && [ -e "$2" ] && [ "$1" -ef "$2" ]; }
# The awk branch finds the overlay older builds mounted (a soft reboot keeps it).
our_manifest() {
    same_file "$R/manifest" "$VINTF" ||
    awk -v t="$VINTF" '$5==t {for(i=7;i<=NF;i++) if($i=="-") own=($(i+1)=="overlay" && $(i+2)=="mosey99_vintf")} END{exit !own}' /proc/self/mountinfo
}
declared() { "$M/bin/service_declaration_probe" | grep -F "\"name\":\"$SERVICE\",\"declared\":true" >/dev/null; }
vintf_down() {
    # Drop the declaration first. Restoring the original APEX mtime then invalidates libvintf.
    if our_manifest; then umount "$VINTF" || return 1; fi
    if same_file "$apex_copy" "$APEX"; then umount "$APEX" || return 1; fi
    if [ -e "$R/vintf.active" ]; then
        [ ! -e "$VINTF/$FRAGMENT" ] && ! same_file "$apex_copy" "$APEX" || return 1
        rm -f "$R/vintf.active"
    fi
}
vintf_up() {
    if our_manifest && same_file "$apex_copy" "$APEX"; then declared && return 0; fi
    vintf_down || return 1
    [ "$(/system/bin/getprop apexd.status)" = ready ] || [ "$(/system/bin/getprop apex.all.ready)" = true ] || return 1
    [ -s "$APEX" ] && [ ! -e "$VINTF/$FRAGMENT" ] || return 1
    # A tmpfs copy of the stock fragments plus ours, bind-mounted over the directory. An overlay here
    # fails with EINVAL when Mountify's /system_ext overlays are stacked twice (kernel depth limit 2).
    rm -rf "$R/manifest" && mkdir "$R/manifest" && cp -a "$VINTF/." "$R/manifest/" &&
    cp "$M/vintf/$FRAGMENT" "$R/manifest/$FRAGMENT" &&
    chmod 0755 "$R/manifest" && chmod 0644 "$R/manifest/$FRAGMENT" &&
    /system/bin/chcon -R u:object_r:system_file:s0 "$R/manifest" || return 1
    # cp (without -p) creates a dated copy. Only its mtime changes for the libvintf cache.
    rm -f "$apex_copy" && cp "$APEX" "$apex_copy" &&
    chown "$(stat -c %u:%g "$APEX")" "$apex_copy" &&
    chmod "$(stat -c %a "$APEX")" "$apex_copy" &&
    /system/bin/chcon u:object_r:apex_info_file:s0 "$apex_copy" || return 1
    if [ "$(stat -c %Y "$apex_copy")" = "$(stat -c %Y "$APEX")" ]; then sleep 1; touch "$apex_copy" || return 1; fi
    cmp -s "$APEX" "$apex_copy" && [ "$(stat -c %Y "$apex_copy")" != "$(stat -c %Y "$APEX")" ] || return 1
    if mount -o bind "$R/manifest" "$VINTF" && mount -o remount,bind,ro,nosuid,nodev,noexec "$VINTF" &&
       mount -o bind "$apex_copy" "$APEX" && mount -o remount,bind,ro,nosuid,nodev,noexec "$APEX" &&
       same_file "$APEX" "$apex_copy" && declared; then
        touch "$R/vintf.active"
    else
        vintf_down
        return 1
    fi
}
