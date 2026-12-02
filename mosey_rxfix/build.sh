#!/bin/sh
# Builds mosey_rxfix.apk (Vector/LSPosed module) on Windows Git Bash with the Android SDK (build-tools 36, android-36). Stubs are compile-only.
set -eu
cd "$(dirname "$0")"
SDK=${ANDROID_HOME:-/f/Android/Sdk}
BT=$SDK/build-tools/36.0.0
JAR=$(cygpath -m "$SDK")/platforms/android-36/android.jar
rm -rf build && mkdir -p build/stubs build/classes build/dex build/res
javac -nowarn --release 11 -cp "$JAR" -d build/stubs $(find stubs -name '*.java')
javac -nowarn --release 11 -cp "$JAR;build/stubs" -d build/classes src/mosey/rxfix/Main.java
"$BT/d8.bat" --release --min-api 34 --lib "$JAR" --classpath build/stubs --output build/dex $(find build/classes -name '*.class')
"$BT/aapt2.exe" compile --dir res -o build/res.zip
"$BT/aapt2.exe" link -I "$JAR" --manifest AndroidManifest.xml -A assets -o build/unsigned.apk build/res.zip
(cd build/dex && jar uf ../unsigned.apk classes.dex)
"$BT/zipalign.exe" -f -p 4 build/unsigned.apk build/aligned.apk
[ -f rxfix.jks ] || keytool -genkeypair -keystore rxfix.jks -storepass android -keypass android -alias rxfix \
    -keyalg RSA -keysize 2048 -validity 10000 -dname CN=mosey-rxfix >/dev/null
"$BT/apksigner.bat" sign --ks rxfix.jks --ks-pass pass:android --out mosey_rxfix.apk build/aligned.apk
"$BT/apksigner.bat" verify mosey_rxfix.apk
sha256sum mosey_rxfix.apk
