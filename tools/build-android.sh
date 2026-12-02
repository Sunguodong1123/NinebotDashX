#!/bin/sh
# Standalone SDK build for offline machines. Supply an Android debug key or your own signing details.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
sdk=${ANDROID_HOME:?"Set ANDROID_HOME to your Android SDK"}
jdk=${JAVA_HOME:?"Set JAVA_HOME to a JDK 17 installation"}
export JAVA_HOME="$jdk" PATH="$jdk/bin:$PATH"
bt="$sdk/build-tools/${BUILD_TOOLS:-34.0.0}"; platform="$sdk/platforms/android-34/android.jar"
out=${1:-"$root/android/app/build/outputs/apk/offline/NinebotDashX-android-0.4.22.apk"}
stage=$(mktemp -d);trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/classes" "$stage/dex" "$(dirname "$out")"
manifest="$stage/AndroidManifest.xml"
sed 's#<manifest #<manifest package="app.ninebot.dash" android:versionCode="32" android:versionName="0.4.22" #' "$root/android/app/src/main/AndroidManifest.xml" > "$manifest"
"$bt/aapt2" compile --dir "$root/android/app/src/main/res" -o "$stage/res.zip"
"$bt/aapt2" link --min-sdk-version 26 --target-sdk-version 34 -I "$platform" --manifest "$manifest" -A "$root/android/app/src/main/assets" -A "$root/LICENSES" -o "$stage/app.apk" "$stage/res.zip"
java_sources="$root/android/app/src/main/java"
kotlin_sources="$root/android/app/src/main/kotlin"
compile_classpath="$platform"
set --
if [ -d "$kotlin_sources" ]; then
    kotlin_jar="$stage/kotlin.jar"
    kotlin_compiler=${KOTLIN_HOME:+$KOTLIN_HOME/bin/kotlinc}
    if [ -z "$kotlin_compiler" ]; then
        kotlin_compiler=$(command -v kotlinc || :)
    fi
    if [ -n "$kotlin_compiler" ]; then
        "$kotlin_compiler" -no-reflect -jvm-target 1.8 -classpath "$platform" \
            -include-runtime -d "$kotlin_jar" "$kotlin_sources" "$java_sources"
        set -- "$kotlin_jar"
        compile_classpath="$platform:$kotlin_jar"
    else
        # Use the Kotlin compiler already bundled with the pinned Gradle wrapper.
        wrapper="$root/android/gradle/wrapper/gradle-wrapper.properties"
        distribution=$(sed -n 's|^distributionUrl=.*/\([^/]*\)\.zip$|\1|p' "$wrapper")
        gradle_cache=${GRADLE_USER_HOME:-$HOME/.gradle}
        kotlin_lib=
        for candidate in "$gradle_cache/wrapper/dists/$distribution"/*/"${distribution%-*}"/lib; do
            for compiler in "$candidate"/kotlin-compiler-embeddable-*.jar; do
                stdlib="$candidate/kotlin-stdlib-${compiler##*/kotlin-compiler-embeddable-}"
                if [ -f "$compiler" ] && [ -f "$stdlib" ]; then
                    kotlin_lib="$candidate"
                    break 2
                fi
            done
        done
        if [ -z "$kotlin_lib" ]; then
            echo "Set KOTLIN_HOME, install kotlinc, or cache the Android Gradle wrapper distribution." >&2
            exit 1
        fi
        "$jdk/bin/java" -cp "$kotlin_lib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
            -no-stdlib -no-reflect -jvm-target 1.8 -classpath "$platform:$stdlib" \
            -d "$kotlin_jar" "$kotlin_sources" "$java_sources"
        compile_classpath="$platform:$kotlin_jar:$stdlib"
        set -- "$kotlin_jar" "$stdlib"
    fi
fi
find "$java_sources" -name '*.java' > "$stage/sources"
"$jdk/bin/javac" -encoding UTF-8 -source 8 -target 8 -classpath "$compile_classpath" -d "$stage/classes" @"$stage/sources"
"$jdk/bin/jar" cf "$stage/classes.jar" -C "$stage/classes" .
"$bt/d8" --min-api 26 --lib "$platform" --output "$stage/dex" "$stage/classes.jar" "$@"
(cd "$stage/dex" && zip -q -0 "$stage/app.apk" classes*.dex)
"$bt/zipalign" -f -p 4 "$stage/app.apk" "$stage/aligned.apk"
# The default here is the Android SDK's conventional developer debug key.
export DASH_STORE_PASS=${DASH_STORE_PASS:-android}
"$bt/apksigner" sign --ks "${DASH_KEYSTORE:-$HOME/.android/debug.keystore}" --ks-pass env:DASH_STORE_PASS --out "$out" "$stage/aligned.apk"
"$bt/apksigner" verify --verbose "$out"
"$bt/aapt" dump badging "$out" | head -4
