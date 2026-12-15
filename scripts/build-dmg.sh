#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
output="${1:-$root/dist/MirrorMan.dmg}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
mkdir -p .build
build="$root/.build"
prefix="$(brew --prefix)"
engine_version=5.1
app_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)"
archive="$build/scrcpy-$engine_version.tar.gz"
checksum=af919613f5676cd5310e5b0a4a9bbf58f8f34dd35ff34f00d3ba5f2d93958763
if [ ! -f "$archive" ]; then
    curl --fail --silent --show-error --location \
        "https://codeload.github.com/Genymobile/scrcpy/tar.gz/refs/tags/v$engine_version" -o "$archive.tmp"
    mv "$archive.tmp" "$archive"
fi
printf '%s  %s\n' "$checksum" "$archive" | shasum -a 256 -c -
server="$prefix/share/scrcpy/scrcpy-server"
printf '%s  %s\n' 7adb82c9634e015df3b34d7eef44a2a0fde4cd2a5d302a886e438e47f15c1739 "$server" | shasum -a 256 -c - || {
    echo "scrcpy $engine_version 서버가 필요합니다. README의 빌드 조건을 확인하세요." >&2
    exit 1
}
staging="$(mktemp -d "${TMPDIR:-/tmp}/sideflip.XXXXXX")"
cleanup() { rm -rf "$staging"; }
trap cleanup EXIT
tar -xzf "$archive" -C "$staging"
source="$staging/scrcpy-$engine_version"
patch -d "$source" -p1 < Engine/sideflip.patch
export MACOSX_DEPLOYMENT_TARGET=14.0
export PKG_CONFIG_PATH="$prefix/opt/ffmpeg/lib/pkgconfig:$prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
meson setup "$staging/engine" "$source" -Dportable=true -Dprebuilt_server="$server" --buildtype=release
ninja -C "$staging/engine"
volume="$staging/volume"
app="$volume/MirrorMan.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/Engine"
cp "$staging/engine/app/scrcpy" "$contents/Resources/Engine/"
cp "$server" Engine/LICENSE-scrcpy "$contents/Resources/Engine/"
cp App/Info.plist "$contents/"
ditto App/BrandIcons "$contents/Resources/BrandIcons"
ditto App/GuideImages "$contents/Resources/GuideImages"
swiftc -O -target "$(uname -m)-apple-macos14.0" App/*.swift -o "$contents/MacOS/MirrorMan"
swift scripts/icon.swift docs/brand/mirrorman-mark.png "$staging/MirrorMan.iconset"
iconutil -c icns "$staging/MirrorMan.iconset" -o "$contents/Resources/MirrorMan.icns"
xattr -cr "$app"
codesign --force --sign - "$contents/Resources/Engine/scrcpy"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
swift scripts/icon.swift docs/brand/mirrorman-mark.png "$staging/Installer.iconset" installer
iconutil -c icns "$staging/Installer.iconset" -o "$volume/.VolumeIcon.icns"
xcrun SetFile -a C "$volume"
ln -s /Applications "$volume/Applications"
hdiutil create -volname MirrorMan -srcfolder "$volume" -format UDZO -ov "$output"
swift scripts/style-dmg.swift "$output" "$volume/.VolumeIcon.icns" "$app_version"
hdiutil verify "$output"
ditto "$app" "$build/MirrorMan.app"
