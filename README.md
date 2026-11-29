# x300pro-cn-airdrop

AirDrop support through Quick Share for vivo X300 Pro CN variant.

> DO AT YOUR OWN RISK! THIS PROCEDURE NEEDS TEMPROOT. IF YOUR ROOT DOES NOT SURVIVE
> A REBOOT, THE MODULE STOPS WORKING UNTIL ROOT IS ACTIVE AGAIN!

## What it does
- Starts vivo's stock AirDrop driver (`wonder.ko`). The CN firmware has it but never turns it on.
- Adds Google's `mosey_server` daemon and the Quick Share extension app.
- Keeps the Quick Share extension running so iPhones can always see your phone.
- Action button turns AirDrop support on or off and shows the status.

## Requirements
- vivo X300 Pro CN (V2502A) on `PD2502_A_17.1.13.6.W10`. Any other firmware is refused.
- Root with KernelSU plus a small mount module (Mountify).
- Google Play services, Quick Share, and Quick Share extension **60715** from the Play Store.
- Optional: Vector (LSPosed) with `mosey_rxfix` for fast receive.
- vivo X300 CN (V2509A) isn't confirmed working yet (someone pls test)

## Speed (measured) (i love speedtesting)
| Direction | Speed |
|---|---|
| vivo → iPhone | ~20.8 MB/s |
| iPhone → vivo | ~7–9 MB/s with `mosey_rxfix`, ~0.7 MB/s without |

## Build
<sub>I wont confirm you can build it, just take the zip from Releases tab and install for the best experience</sub>

Google's binaries are not included. Put `mosey_server`, `libmosey_daemon_ffi.so` and
`MoseyApp.apk` in `blobs/` (sources and sha256 in `blobs/README.md`), then run:

```
python tools/build_zip.py
```

Output: `out/x300pro-cn-airdrop.zip`. Rebuilding `wonder_attach.ko` needs a Linux GKI 6.12 kernel tree.

## Install / remove
Flash the zip in the KernelSU manager and reboot. Then press Action to turn AirDrop support on or off.

Uninstall from the manager will restore permissions and Quick Share extension's component state.

## Disclaimer
I made this in my free time while daily driving and modding my device. It is not affiliated with or
endorsed by vivo, Google or Apple.

- It loads a kernel module. If something goes wrong it can break Wi-Fi or Quick Share, or reboot your phone.
- I have only tested it on my own device with the firmware listed above. Other builds are refused to work on purpose, and will be adding/added support if I still have my free time.
- vivo's and Google's binaries belong to them and are not in this repo.
- It comes as-is, with no warranty at all. You are responsible for your device and your data.
