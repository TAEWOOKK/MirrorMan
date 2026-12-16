#!/bin/bash
set -euo pipefail

archive="$(cygpath -u "$MIRRORMAN_SOURCE_ARCHIVE")"
server="$(cygpath -u "$MIRRORMAN_SERVER_FILE")"
work="$(cygpath -u "$MIRRORMAN_WINDOWS_WORK")"
patch_file="$(cygpath -u "$MIRRORMAN_PATCH_FILE")"
tar -xzf "$archive" -C "$work"
source="$work/scrcpy-5.1"
patch -d "$source" -p1 < "$patch_file"
cp "$server" "$source/scrcpy-server-prebuilt"
meson setup "$work/engine-build" "$source" -Dportable=true -Dusb=false -Dprebuilt_server=scrcpy-server-prebuilt \
    -Dc_link_args=-static-libgcc --buildtype=release
meson compile -C "$work/engine-build"
