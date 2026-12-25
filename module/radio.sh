# Entered only after sys.boot_completed and Android Wi-Fi readiness.
# Per supported firmware: our attach module, then the file and build-id note digests of vivo's
# wonder.ko and the MTK Wi-Fi driver. The attach module carries the same two build IDs.
case "$(uname -r)" in
    6.12.58-android16-6-g7dd0640b94c9-abogki583693127-4k)   # PD2502_A_17.1.13.6
        KO=wonder_attach.ko KO_SUM=cd09997330566ed321f9408b8bee4ac77fe0e37f802cccbfb5f814fb2894bf1b
        WONDER_SUM=b0b08efe99dd571e7b57daa9ae091e0c1ccf328039388666f24a9923a270de97
        WONDER_NOTE=bffbf7724d211891bd5dfeb3d75392b0b8da5d296d31e0f4521a4bad50533b4d
        MTK_SUM=a63ca57d8e6eacd57f3a0dead9ad8ec306eb6199b59b4e33cbc6e47f5691207d
        MTK_NOTE=2d22606617436975a904b98e7a0473826276cc49e669f59a8dd484c43e08a84b ;;
    6.12.81-android16-6-g653286294e02-abogki584972954-4k)   # PD2502_A_17.1.13.12 and 17.1.13.26 (same kernel and stock drivers)
        KO=wonder_attach_13.12.ko KO_SUM=fa6b926c704ad476977ece2b6d6ea5f496231b98a10ce115d54d9308df43a46d
        WONDER_SUM=c982ed7b6d8babafce72ac27724cab912a6989807e88d9bd728a9bd8de25c5e7
        WONDER_NOTE=63f534d0f78836b86f9f577560a05358dcb3213966d95040273cc8c9a148981e
        MTK_SUM=4664df64a91491eeaddc4f3be26f0de96f235f5da703d0bc58ced2c27c4f036b
        MTK_NOTE=2298867592985e232bb7ca4847d0e9994c7168a5c89869d8ebbca15f6b23339b ;;
    *) KO= ;;   # unsupported firmware: attach refuses
esac
MTK=wlan_drv_gen4m_6993_6653
DONOR=/soc/thermal_lifespan
P=/sys/bus/platform
PHY=/sys/class/ieee80211/wonder

stock_module() {
    local name=$1 filehash=$2 notehash=$3 root note
    [ -d "/sys/module/$name" ] || return 1
    for root in /vendor_dlkm/lib/modules /vendor/lib/modules; do
        [ ! -r "$root/$name.ko" ] || break
    done
    [ "$(digest "$root/$name.ko")" = "$filehash" ] || return 1
    note=/sys/module/$name/notes/.note.gnu.build-id
    [ ! -r "$note" ] || [ "$(digest "$note")" = "$notehash" ]
}
bound() {
    [ -d /sys/module/wonder_attach ] && [ -d "$PHY" ] &&
    [ "$(cat /sys/module/wonder_attach/parameters/provider_node)" = "$DONOR" ] &&
    [ "$(readlink -f "$P/devices/wonder-device/driver")" = "$P/drivers/wonder" ] &&
    [ "$(readlink -f "$P/devices/vendor_wonder_dev/driver")" = "$P/drivers/vendor_wonder_dev" ]
}
attach() {
    local path entry old note
    [ -n "$KO" ] && [ "$(digest "$M/$KO")" = "$KO_SUM" ] &&
    [ -r "/sys/firmware/devicetree/base$DONOR/phandle" ] && [ -e /sys/class/net/wondertap0 ] &&
    [ "$(cat /sys/module/wonder/parameters/physical_name)" = wondertap0 ] &&
    [ "$(readlink -f "$P/drivers/wonder/module")" = /sys/module/wonder ] &&
    [ "$(readlink -f "$P/drivers/vendor_wonder_dev/module")" = "/sys/module/$MTK" ] &&
    stock_module wonder "$WONDER_SUM" "$WONDER_NOTE" &&
    stock_module "$MTK" "$MTK_SUM" "$MTK_NOTE" || return 1
    for old in wonder_v70_provider wonder_v70_consumer wonder_v70_broker; do
        [ ! -d "/sys/module/$old" ] || return 1
    done
    if [ -d /sys/module/wonder_attach ]; then
        # Match the resident build-id note to the one taken from the pinned r41 ELF (same in both files).
        note=/sys/module/wonder_attach/notes/.note.gnu.build-id
        if [ -r "$note" ]; then
            [ "$(digest "$note")" = 0d5b41f84923be72a9358f62a46d64c3d7b0bc3a24d2d9c5daf3d62bb0e8f0ea ] || return 1
        else
            [ -f "$R/attached" ] || return 1
        fi
        bound || return 1
    else
        [ ! -e "$R/probe-failed" ] && [ ! -e "$PHY" ] && [ ! -e /sys/class/net/wonder0 ] &&
        [ ! -e "$P/devices/wonder-device" ] && [ ! -e "$P/devices/vendor_wonder_dev" ] || return 1
        for path in "$P/drivers/wonder" "$P/drivers/vendor_wonder_dev"; do
            for entry in "$path"/*; do
                [ ! -L "$entry" ] || [ "${entry##*/}" = module ] || return 1
            done
        done
        # A failed stock probe can leak a singleton. Never retry insertion in that kernel boot.
        touch "$R/probe-failed" || return 1
        insmod "$M/$KO" "provider_node=$DONOR" && bound || return 1
        rm -f "$R/probe-failed"
    fi
    touch "$R/attached"
}
detach() {
    [ -d /sys/module/wonder_attach ] || { rm -f "$R/attached"; return 0; }
    [ -f "$R/attached" ] && bound || return 1
    if [ -e /sys/class/net/wonder0 ]; then
        [ "$(readlink -f /sys/class/net/wonder0/phy80211)" = "$(readlink -f "$PHY")" ] &&
        /system/bin/iw dev wonder0 del || return 1
    fi
    rmmod wonder_attach && [ ! -e "$PHY" ] && rm -f "$R/attached"
}
