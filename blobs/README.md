# blobs

Google's files are not in this repo. The first three come from the vivo X300 Pro global firmware
`PD2502F_EX_A_16.0.25.7.W20` (OriginOS 6). `tools/build_zip.py` only accepts these exact files.

| File | SHA-256 |
|---|---|
| `mosey_server` | `a5513681f8de8e23c65c8d5d441f6042751e6aad35b4a8216b7b841438f2d963` |
| `libmosey_daemon_ffi.so` | `7de30b96a0a413eb6348860e76fb2032edf7f350658857bea3c2862b666dd9e7` |
| `MoseyApp.apk` (versionCode 16753) | `927374ca16e8c19aecbe29eda0a4454ca27f252e9a82c19f26297e4e6c095f31` |
| `QuickShareExtension.apkm` (1.0.1019059359, versionCode 90343, arm64-v8a 320-480dpi, from APKMirror) | `745c526e60ae98339175baf46e3a4e4f079da8190f78dd3a90083c2c852908e4` |

The module installs the `.apkm` splits on install. That update runs over `MoseyApp.apk`.
