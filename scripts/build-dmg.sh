#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
output="${1:-$root/dist/MirrorMan.dmg}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
mkdir -p .build
build="$root/.build"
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
server="$build/scrcpy-server-v$engine_version"
server_checksum=7adb82c9634e015df3b34d7eef44a2a0fde4cd2a5d302a886e438e47f15c1739
if [ ! -f "$server" ]; then
    curl -fsSL --retry 2 "https://github.com/Genymobile/scrcpy/releases/download/v$engine_version/scrcpy-server-v$engine_version" \
        -o "$server.tmp"
    printf '%s  %s\n' "$server_checksum" "$server.tmp" | shasum -a 256 -c -
    mv "$server.tmp" "$server"
fi
printf '%s  %s\n' "$server_checksum" "$server" | shasum -a 256 -c -
staging="$(mktemp -d "${TMPDIR:-/tmp}/mirrorman.XXXXXX")"
cleanup() { rm -r "$staging"; }
trap cleanup EXIT
tar -xzf "$archive" -C "$staging"
source="$staging/scrcpy-$engine_version"
patch -d "$source" -p1 < Engine/sideflip.patch
export MACOSX_DEPLOYMENT_TARGET=14.0
recipe="$(shasum -a 256 scripts/build-runtime.sh | cut -c 1-16)"
runtime="$build/runtime-$(uname -m)-$recipe"
runtime_downloads="$build/runtime-downloads"
if [ ! -f "$runtime/.ready" ]; then
    scripts/build-runtime.sh "$runtime_downloads" "$runtime"
    touch "$runtime/.ready"
fi
unset PKG_CONFIG_PATH DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH
export PKG_CONFIG_LIBDIR="$runtime/lib/pkgconfig"
meson setup "$staging/engine" "$source" -Dportable=true -Dprebuilt_server="$server" --buildtype=release
ninja -C "$staging/engine"
volume="$staging/volume"
app="$volume/MirrorMan.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/Engine"
cp "$staging/engine/app/scrcpy" "$contents/Resources/Engine/"
cp "$server" "$contents/Resources/Engine/scrcpy-server"
cp Engine/LICENSE-scrcpy "$source/app/data/scrcpy.png" "$source/app/data/disconnected.png" "$contents/Resources/Engine/"
ditto "$runtime/licenses" "$contents/Resources/Licenses"
python3 scripts/bundle-runtime.py "$runtime/lib" "$contents"
cp App/Info.plist "$contents/"
cp App/Credits.html "$contents/Resources/"
ditto App/BrandIcons "$contents/Resources/BrandIcons"
ditto App/GuideImages "$contents/Resources/GuideImages"
swiftc -O -target "$(uname -m)-apple-macos14.0" App/*.swift -o "$contents/MacOS/MirrorMan"
swift scripts/icon.swift docs/brand/mirrorman-mark.png "$staging/MirrorMan.iconset"
iconutil -c icns "$staging/MirrorMan.iconset" -o "$contents/Resources/MirrorMan.icns"
xattr -cr "$app"
for library in "$contents/Frameworks/"*.dylib; do
    codesign --force --sign - "$library"
done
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
ditto --noextattr "$app" "$build/MirrorMan.app"
source_package="$staging/source-package"
mkdir -p "$source_package/archives" "$source_package/scripts" "$source_package/Engine"
cp "$archive" "$runtime_downloads/ffmpeg-9.1.tar.xz" "$runtime_downloads/sdl-3.4.22.tar.gz" \
    "$runtime_downloads/libusb-1.0.30.tar.bz2" "$source_package/archives/"
cp scripts/build-runtime.sh "$source_package/scripts/"
cp Engine/sideflip.patch Engine/LICENSE-scrcpy "$source_package/Engine/"
tar -czf "${output%.dmg}-sources.tar.gz" -C "$source_package" .
