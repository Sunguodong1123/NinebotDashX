#!/bin/sh
# Standalone SDK build for offline machines. Supply an Android debug key or your own signing details.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sdk=${ANDROID_HOME:?"Set ANDROID_HOME to your Android SDK"}
jdk=${JAVA_HOME:?"Set JAVA_HOME to a JDK 17 installation"}
export JAVA_HOME="$jdk" PATH="$jdk/bin:$PATH"
bt="$sdk/build-tools/${BUILD_TOOLS:-34.0.0}"; platform="$sdk/platforms/android-34/android.jar"
out=${1:-"$root/android/app/build/outputs/apk/offline/NinebotDashX-android-0.4.11.apk"}
stage=$(mktemp -d);trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/classes" "$stage/dex" "$(dirname "$out")"
manifest="$stage/AndroidManifest.xml"
sed 's#<manifest #<manifest package="app.ninebot.dash" android:versionCode="21" android:versionName="0.4.11" #' "$root/android/app/src/main/AndroidManifest.xml" > "$manifest"
"$bt/aapt2" compile --dir "$root/android/app/src/main/res" -o "$stage/res.zip"
"$bt/aapt2" link --min-sdk-version 26 --target-sdk-version 34 -I "$platform" --manifest "$manifest" -A "$root/android/app/src/main/assets" -o "$stage/app.apk" "$stage/res.zip"
find "$root/android/app/src/main/java" -name '*.java' > "$stage/sources"
"$jdk/bin/javac" -encoding UTF-8 -source 8 -target 8 -classpath "$platform" -d "$stage/classes" @"$stage/sources"
"$jdk/bin/jar" cf "$stage/classes.jar" -C "$stage/classes" .
"$bt/d8" --min-api 26 --lib "$platform" --output "$stage/dex" "$stage/classes.jar"
(cd "$stage/dex" && zip -q -0 "$stage/app.apk" classes.dex)
"$bt/zipalign" -f -p 4 "$stage/app.apk" "$stage/aligned.apk"
# The default here is the Android SDK's conventional developer debug key.
export DASH_STORE_PASS=${DASH_STORE_PASS:-android}
"$bt/apksigner" sign --ks "${DASH_KEYSTORE:-$HOME/.android/debug.keystore}" --ks-pass env:DASH_STORE_PASS --out "$out" "$stage/aligned.apk"
"$bt/apksigner" verify --verbose "$out"
"$bt/aapt" dump badging "$out" | head -4
