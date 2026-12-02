# x300pro-cn-airdrop

AirDrop support through Quick Share for vivo X300 Pro CN variant.

Inspired by [mosey-extended](https://github.com/thelok1s/mosey-extended) by thelok1s.

> DO AT YOUR OWN RISK! THIS PROCEDURE NEEDS TEMPROOT. IF YOU DO A REBOOT
> ON THE DEVICE, THE MODULE STOPS WORKING UNTIL ROOT IS ACTIVE AGAIN!

## What it does
The CN firmware already has vivo's AirDrop driver (`wonder.ko`), it's just never turned on. This module turns it on and adds Google's `mosey_server` and the Quick Share extension app. It also keeps the extension running, so iPhones can always see your phone. It also unlocks Quick Share on CN firmware, so you don't need a separate unlock module.

## Requirements
- vivo X300 Pro CN (V2502A) on `PD2502_A_17.1.13.6.W10` **only**
- Root with KernelSU plus a small mount module ([Mountify](https://mmrl.dev/repository/zguectZGR/mountify)).
- [Quick Share extension 1.0.927074190](https://www.apkmirror.com/apk/google-inc/quick-share-extension/quick-share-extension-1-0-927074190-release/quick-share-extension-1-0-927074190-2-android-apk-download/)
- Vector (LSPosed) with `mosey_rxfix` for fast receive (**optional**)
- vivo X300 CN (V2509A) isn't confirmed working yet (someone pls test)

## Speed (measured) (i love speedtesting)
| Direction | Speed |
|---|---|
| vivo to iPhone | ~20.8 MB/s |
| iPhone to vivo, with `mosey_rxfix` | 7 to 9 MB/s |
| iPhone to vivo, without it | ~0.7 MB/s |

## Install / remove
Instruction will be updated in a later time.

For temproot, install these APKs: [Shark-en](https://github.com/kpgc10kai/Shark-en/releases/tag/Shark-en_2.5.18) and [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next/releases/download/v3.4.2/KernelSU_Next_v3.4.2_33355-release.apk)

Flash the zip in the KernelSU manager and reboot. Then press **Action** to turn AirDrop support on or off, it also shows the status.

Uninstall from the manager will restore permissions and Quick Share extension's component state.

## Build
<sub>I wont confirm you can build it, just take the zip from **Releases** tab and install for the best experience</sub>

Google's files are not in this repo. Put `mosey_server`, `libmosey_daemon_ffi.so` and `MoseyApp.apk` in `blobs/` (see `blobs/README.md`), then run:

```
python tools/build_zip.py
```

You get `out/x300pro-cn-airdrop.zip`. Rebuilding `wonder_attach.ko` needs a Linux GKI 6.12 kernel tree.

## Disclaimer
I made this in my free time while daily driving and modding my device. It is **not** affiliated with or endorsed by vivo, Google LLC or Apple Inc.

All trademarks belong to their respective owners.

- It loads a kernel module. If something goes wrong it can break Wi-Fi or Quick Share, or reboot your phone.
- I have only tested it on my own device with the firmware listed above. Other builds are refused to work on purpose, and will be adding/added support if I still have my free time.
- vivo's and Google's files belong to them and are not in this repo.
- It comes as-is, with **no warranty** at all. You are responsible for your device and your data.
