#!/bin/bash
# Exercise scroll math, the actual controller queue, touch boundaries and the timer.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
recipe="$(shasum -a 256 scripts/build-runtime.sh | cut -c 1-16)"
runtime="$root/.build/runtime-$(uname -m)-$recipe"
archive="$root/.build/scrcpy-5.1.tar.gz"
server="$root/.build/scrcpy-server-v5.1"
if [[ ! -f "$archive" || ! -f "$server" || ! -f "$runtime/.ready" ]]; then
    echo 'Run scripts/build-dmg.sh once before the scroll tests.' >&2
    exit 1
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/mirrorman-scroll-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
tar -xzf "$archive" -C "$work"
source="$work/scrcpy-5.1"
patch -s -d "$source" -p1 < Engine/sideflip.patch
cp Engine/sideflip-scroll.h "$source/app/src/sideflip-scroll.h"
export MACOSX_DEPLOYMENT_TARGET=14.0
unset PKG_CONFIG_PATH DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH
export PKG_CONFIG_LIBDIR="$runtime/lib/pkgconfig"
meson setup "$work/build" "$source" -Dportable=true -Dprebuilt_server="$server" --buildtype=debug >/dev/null
ninja -C "$work/build" app/test_control_msg_serialize >/dev/null
meson test -C "$work/build" test_control_msg_serialize --print-errorlogs
clang -Wall -Wextra -Werror Tests/scroll_merge_test.c -o "$work/scroll-merge"
"$work/scroll-merge"
common=(-std=gnu11 -ffunction-sections -fdata-sections -I"$work/build/app" -I"$source/app/src" -I"$runtime/include" -L"$runtime/lib" -Wl,-rpath,"$runtime/lib" -Wl,-dead_strip -lSDL3 -lavcodec -lavformat -lavutil -lswresample)
clang Tests/scroll_queue_test.c "$source/app/src/controller.c" "$source/app/src/control_msg.c" "$source/app/src/compat.c" "$source/app/src/util/memory.c" "${common[@]}" -o "$work/scroll-queue"
"$work/scroll-queue"
clang Tests/scroll_momentum_test.c "${common[@]}" -o "$work/scroll-momentum"
"$work/scroll-momentum"
echo 'Scroll math, queue and momentum tests passed.'
