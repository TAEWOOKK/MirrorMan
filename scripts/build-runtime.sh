#!/bin/bash
set -euo pipefail

# Build only the shared libraries used by the macOS engine.
cache="$1"
prefix="$2"
mkdir -p "$cache"
work="$(mktemp -d "${TMPDIR:-/tmp}/mirrorman-runtime.XXXXXX")"
trap 'rm -r "$work"' EXIT
jobs="$(sysctl -n hw.logicalcpu)"
export MACOSX_DEPLOYMENT_TARGET=14.0

fetch() {
    local url="$1" filename="$2" checksum="$3"
    if [ ! -f "$cache/$filename" ]; then
        curl -fsSL --retry 2 "$url" -o "$work/$filename"
        printf '%s  %s\n' "$checksum" "$work/$filename" | shasum -a 256 -c -
        mv "$work/$filename" "$cache/$filename"
    fi
    printf '%s  %s\n' "$checksum" "$cache/$filename" | shasum -a 256 -c -
    tar -xf "$cache/$filename" -C "$work"
}

fetch https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz ffmpeg-9.1.tar.xz \
    1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
fetch https://codeload.github.com/libsdl-org/SDL/tar.gz/refs/tags/release-3.4.22 sdl-3.4.22.tar.gz \
    57f2e10625fcc9190e3393d1c28dc9162e86c72414c50fff679d3e3c3519c349
fetch https://github.com/libusb/libusb/releases/download/v1.0.30/libusb-1.0.30.tar.bz2 libusb-1.0.30.tar.bz2 \
    fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf

cmake -S "$work/SDL-release-3.4.22" -B "$work/sdl-build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF
cmake --build "$work/sdl-build" --parallel "$jobs"
cmake --install "$work/sdl-build"

(
    cd "$work/libusb-1.0.30"
    ./configure --prefix="$prefix" --enable-shared --disable-static
    make -j"$jobs"
    make install
)
(
    cd "$work/ffmpeg-9.1"
    ./configure --prefix="$prefix" --install-name-dir=@rpath --enable-shared \
        --disable-static --disable-programs --disable-doc --disable-avdevice \
        --disable-avfilter --disable-swscale --disable-network --disable-everything \
        --disable-autodetect --disable-x86asm --enable-zlib --enable-swresample \
        --enable-decoder=h264,hevc,av1,vp8,vp9,pcm_s16le,opus,aac,flac,png \
        --enable-protocol=file --enable-demuxer=image2 --enable-parser=png \
        --enable-muxer=matroska,mp4,opus,flac,wav --enable-videotoolbox \
        --enable-hwaccel=h264_videotoolbox,hevc_videotoolbox,av1_videotoolbox,vp9_videotoolbox
    make -j"$jobs"
    make install
)
mkdir -p "$prefix/licenses"
cp "$work/ffmpeg-9.1/COPYING.LGPLv2.1" "$prefix/licenses/FFmpeg-LGPL-2.1.txt"
cp "$work/libusb-1.0.30/COPYING" "$prefix/licenses/libusb-LGPL-2.1.txt"
cp "$work/SDL-release-3.4.22/LICENSE.txt" "$prefix/licenses/SDL-license.txt"
