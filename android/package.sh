#!/usr/bin/env bash
set -euo pipefail
version=${1:?version required}
code=$(sed -nE 's/^version: .*\+([0-9]+)$/\1/p' pubspec.yaml)
sdk=${ANDROID_HOME:?}
tools=$sdk/build-tools/35.0.0
platform=$sdk/platforms/android-35/android.jar
if [[ ! -x $tools/aapt2 || ! -f $platform ]]; then
    "$sdk/cmdline-tools/latest/bin/sdkmanager" 'build-tools;35.0.0' 'platforms;android-35'
fi
export PATH="$tools:$PATH"
out=$PWD/build/apk
native=$PWD/build/android-native
mkdir -p "$out"/{res/drawable,classes,assets,lib/arm64-v8a} dist
cp native/kuon.png "$out/res/drawable/"
cp "$native"/*.txt LICENSE "$out/assets/"
cp "$native/libopenconnect.so" "$out/lib/arm64-v8a/"
javac --release 8 -d "$out/tests" android/Route.java test/RouteTest.java
java -ea -cp "$out/tests" com.kuon.connect.RouteTest
aapt2 compile --dir "$out/res" -o "$out/res.zip"
aapt2 link -I "$platform" --manifest android/AndroidManifest.xml --min-sdk-version 26 \
    --target-sdk-version 35 --version-code "$code" --version-name "$version" \
    -A "$out/assets" -o "$out/raw.apk" "$out/res.zip"
javac -encoding UTF-8 --release 8 -classpath "$platform" -d "$out/classes" \
    android/*.java "$native/LibOpenConnect.java"
(
    cd "$out"
    jar cf classes.jar -C classes .
    d8 --min-api 26 --lib "$platform" --output . classes.jar
    zip -q raw.apk classes.dex lib/arm64-v8a/libopenconnect.so
    zipalign -P 16 -f 4 raw.apk aligned.apk
    aapt dump badging aligned.apk > manifest.txt
    grep -F "name='com.kuon.connect'" manifest.txt
    grep -F "native-code: 'arm64-v8a'" manifest.txt
    grep -F "launchable-activity: name='com.kuon.connect.MainActivity'" manifest.txt
)
