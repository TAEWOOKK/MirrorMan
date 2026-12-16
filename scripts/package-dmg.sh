#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:?Pass the staged MirrorMan.app path}"
output="${2:?Pass the output .dmg path}"
output_dir="$(dirname "$output")"
mkdir -p "$output_dir"
work="$(mktemp -d "${TMPDIR:-/tmp}/mirrorman-package.XXXXXX")"
trap 'rm -r "$work"' EXIT
contents="$app/Contents"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$contents/Info.plist")"
identity="${MIRRORMAN_SIGNING_IDENTITY:--}"
profile="${MIRRORMAN_NOTARY_PROFILE:-}"
library_flags=()
executable_flags=()
if [[ "$identity" != - ]]; then
    library_flags+=(--timestamp)
    executable_flags+=(--timestamp --options runtime)
elif [[ -n "$profile" ]]; then
    echo 'Set MIRRORMAN_SIGNING_IDENTITY to a Developer ID Application identity for notarization.' >&2
    exit 1
fi

xattr -cr "$app"
for library in "$contents/Frameworks/"*.dylib; do
    codesign --force --sign "$identity" ${library_flags[@]+"${library_flags[@]}"} "$library"
done
codesign --force --sign "$identity" ${executable_flags[@]+"${executable_flags[@]}"} "$contents/Resources/Engine/scrcpy"
codesign --force --sign "$identity" ${executable_flags[@]+"${executable_flags[@]}"} "$app"
codesign --verify --deep --strict "$app"

volume="$work/volume"
mkdir "$volume"
ditto --noextattr --norsrc "$app" "$volume/MirrorMan.app"
xattr -cr "$volume/MirrorMan.app"
codesign --verify --deep --strict "$volume/MirrorMan.app"
ln -s /Applications "$volume/Applications"
swift "$root/scripts/icon.swift" "$root/docs/brand/mirrorman-mark.png" "$work/Installer.iconset" installer
iconutil -c icns "$work/Installer.iconset" -o "$volume/.VolumeIcon.icns"
xcrun SetFile -a C "$volume"
image="$work/MirrorMan.dmg"
hdiutil create -volname MirrorMan -srcfolder "$volume" -format UDZO "$image"

if [[ "$identity" != - ]]; then
    codesign --sign "$identity" --timestamp "$image"
    codesign --verify --strict "$image"
fi
if [[ -n "$profile" ]]; then
    xcrun notarytool submit "$image" --keychain-profile "$profile" --wait --output-format json > "$work/notary.json"
    /usr/bin/python3 - "$work/notary.json" <<'PY'
import json
import sys

with open(sys.argv[1]) as result:
    report = json.load(result)
print(report)
if report.get("status") != "Accepted":
    sys.exit("Apple notarization did not accept this disk image.")
PY
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
fi

swift "$root/scripts/style-dmg.swift" "$image" "$volume/.VolumeIcon.icns" "$version"
hdiutil verify "$image"
mv -f "$image" "$output"
