#!/bin/sh
# Baut zig-out/cubescape.apk.
#
# ANDROID_HOME      Android SDK mit "platforms;android-35", "build-tools;35.0.1" und "ndk;27.3.13750724"
# KEYSTORE          Schluessel zum Signieren, Passwort in KEYSTORE_PASS. Updates lassen sich auf dem Handy
#                   nur installieren, wenn sie denselben Schluessel haben. Er gehoert nicht ins Repo.
# TARGETS           Prozessortypen, ohne Angabe alle drei
set -eu
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?fehlt}" "${KEYSTORE:?fehlt}" "${KEYSTORE_PASS:?fehlt}"
export KEYSTORE_PASS
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/27.3.13750724}"
tools=$ANDROID_HOME/build-tools/35.0.1
jar=$ANDROID_HOME/platforms/android-35/android.jar
out=zig-out/android
rm -rf "$out"
mkdir -p "$out/classes" "$out/dex" "$out/assets/assets"

for target in ${TARGETS:-aarch64-linux-android arm-linux-androideabi x86_64-linux-android}; do
    zig build -Dtarget="$target.24" -Doptimize=ReleaseSafe
done

# Das Spiel sucht seine Dateien wie auf dem Desktop unter assets/
cp -r assets/game_binds.json assets/fonts assets/shaders assets/levels "$out/assets/assets/"
javac -nowarn -source 8 -target 8 -bootclasspath "$jar" -d "$out/classes" \
    android/java/io/github/erryo/cubescape/MainActivity.java
"$tools/d8" --release --min-api 24 --lib "$jar" --output "$out/dex" "$out"/classes/io/github/erryo/cubescape/*.class

"$tools/aapt2" compile --dir android/res -o "$out/res.zip"
"$tools/aapt2" link --manifest android/AndroidManifest.xml -I "$jar" -A "$out/assets" -o "$out/raw.apk" "$out/res.zip"
(cd "$out/dex" && zip -q ../raw.apk classes.dex)
# Bibliotheken bleiben unkomprimiert, Android laedt sie direkt aus dem APK
(cd "$out" && zip -q -0 -r raw.apk lib)
"$tools/zipalign" -f -P 16 4 "$out/raw.apk" "$out/aligned.apk"
"$tools/apksigner" sign --ks "$KEYSTORE" --ks-pass env:KEYSTORE_PASS --out zig-out/cubescape.apk "$out/aligned.apk"
"$tools/apksigner" verify zig-out/cubescape.apk
ls -l zig-out/cubescape.apk
