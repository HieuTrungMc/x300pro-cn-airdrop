# mosey_rxfix

LSPosed (Vector) module that fixes slow AirDrop receive (iPhone to vivo).

Quick Share extension 1.0.980159239 reads received files one byte at a time, so receiving is stuck at ~0.7 MB/s. This module makes it read in bulk, which gets 7 to 9 MB/s.

## Use
1. Install `mosey_rxfix.apk`.
2. Enable it in LSPosed. The scope is Quick Share extension (`com.google.android.mosey`), already selected.
3. **Force stop** Quick Share extension so it loads the fix.

It **only** works on Quick Share extension 1.0.980159239. On any other version it does nothing and says so in the LSPosed log.

## Build
Needs the Android SDK (build-tools 36, android-36) and a JDK. In Git Bash on Windows, set `ANDROID_HOME` and run:

```
sh build.sh
```

You get `mosey_rxfix.apk`. The first build makes a new signing key, `rxfix.jks`.
