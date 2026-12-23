#!/bin/sh
# Baut zig-out/cubescape.apk aus dem Web-Build.
#
# Vorher:  zig build -Dtarget=wasm32-emscripten -Doptimize=ReleaseSmall
# Pakete:  apt install aapt apksigner zipalign dalvik-exchange libandroid-23-java default-jdk-headless
# KEYSTORE zeigt auf den Schluessel (Passwort in KEYSTORE_PASS). Updates lassen sich auf dem Handy
# nur installieren, wenn sie mit demselben Schluessel signiert sind. Er gehoert nicht ins Repo.
set -eu
cd "$(dirname "$0")/.."
: "${KEYSTORE:?KEYSTORE ist nicht gesetzt}" "${KEYSTORE_PASS:?KEYSTORE_PASS ist nicht gesetzt}"
export KEYSTORE_PASS
jar=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
out=zig-out/android
rm -rf "$out"
mkdir -p "$out/classes" "$out/assets"

cp zig-out/web/index.html zig-out/web/cubescape.js "$out/assets/"
javac -nowarn -source 8 -target 8 -bootclasspath "$jar" -d "$out/classes" \
    android/java/io/github/erryo/cubescape/MainActivity.java
dalvik-exchange --dex --min-sdk-version=24 --output="$out/classes.dex" "$out/classes"

# Ab Android 11 muss resources.arsc unkomprimiert sein
aapt package -f -0 arsc -M android/AndroidManifest.xml -S android/res -A "$out/assets" -I "$jar" -F "$out/raw.apk"
(cd "$out" && aapt add raw.apk classes.dex >/dev/null)
zipalign -f -p 4 "$out/raw.apk" "$out/aligned.apk"
apksigner sign --ks "$KEYSTORE" --ks-pass env:KEYSTORE_PASS --out zig-out/cubescape.apk "$out/aligned.apk"
apksigner verify --min-sdk-version 24 zig-out/cubescape.apk
ls -l zig-out/cubescape.apk
