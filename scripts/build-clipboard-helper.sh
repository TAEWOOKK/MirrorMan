#!/bin/bash
# Regenerate Engine/android/mirrorman-clipboard.jar from the checked-in source.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
platform="$sdk/platforms/android-36/android.jar"
d8="$sdk/build-tools/36.1.0/d8"
if [[ ! -f "$platform" || ! -x "$d8" ]]; then
    echo 'Android SDK platform 36 and build-tools 36.1.0 are required.' >&2
    exit 1
fi
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
mkdir -p "$build/classes" "$build/dex"
javac -source 8 -target 8 -bootclasspath "$platform" -d "$build/classes" Engine/android/ClipboardImage.java Engine/android/ClipboardImageFast.java Engine/android/FileTransferFast.java
"$d8" --min-api 26 --output "$build/dex" "$build/classes/ClipboardImage.class" "$build/classes/ClipboardImageFast.class" "$build/classes/FileTransferFast.class"
(cd "$build/dex" && jar cf "$OLDPWD/Engine/android/mirrorman-clipboard.jar" classes.dex)
