#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_SDK_ROOT:?Set ANDROID_SDK_ROOT to the Android SDK}"
: "${JAVA_HOME:?Set JAVA_HOME to JDK 17 or later}"
serial="${1:?Pass the serial of a disposable Android emulator}"
build_tools="$ANDROID_SDK_ROOT/build-tools/${ANDROID_BUILD_TOOLS_VERSION:-36.1.0}"
android_jar="$ANDROID_SDK_ROOT/platforms/android-36/android.jar"
adb=("$ANDROID_SDK_ROOT/platform-tools/adb" -s "$serial")
fixtures="$(cd "$(dirname "$0")" && pwd)"

if [[ "$serial" != emulator-* || "$("${adb[@]}" shell getprop ro.kernel.qemu)" != 1 ]]; then
    echo "Use a disposable Android emulator." >&2
    exit 1
fi
packages=(com.kakao.talk com.instagram.android)
for package in "${packages[@]}"; do
    if [[ -n "$("${adb[@]}" shell pm list packages | tr -d '\r' | awk -v p="package:$package" '$0 == p')" ]]; then
        echo "$package is already installed. Use a clean emulator." >&2
        exit 1
    fi
done

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
"$JAVA_HOME/bin/keytool" -genkeypair -keystore "$scratch/qa.jks" -alias qa -keyalg RSA -validity 7 \
    -storepass android -keypass android -dname "CN=MirrorMan QA fixture" >/dev/null
mkdir -p "$scratch/res/values" "$scratch/classes" "$scratch/dex"
cp "$fixtures/ids.xml" "$scratch/res/values/"
"$build_tools/aapt2" compile --dir "$scratch/res" -o "$scratch/res.zip"
"$JAVA_HOME/bin/javac" --release 8 -classpath "$android_jar" -d "$scratch/classes" "$fixtures/Fixture.java"
"$build_tools/d8" --lib "$android_jar" --min-api 34 --output "$scratch/dex" "$scratch/classes/lab/Fixture.class"

for package in "${packages[@]}"; do
    sed "s/PACKAGE_NAME/$package/" "$fixtures/AndroidManifest.xml" > "$scratch/AndroidManifest.xml"
    archive="$scratch/$package.apk"
    "$build_tools/aapt2" link -I "$android_jar" --manifest "$scratch/AndroidManifest.xml" -o "$archive" "$scratch/res.zip"
    (cd "$scratch/dex" && zip -q "$archive" classes.dex)
    "$build_tools/zipalign" -f 4 "$archive" "$scratch/aligned.apk"
    "$build_tools/apksigner" sign --ks "$scratch/qa.jks" --ks-pass pass:android --key-pass pass:android \
        --out "$scratch/signed.apk" "$scratch/aligned.apk"
    "${adb[@]}" install "$scratch/signed.apk"
done
