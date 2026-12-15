#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build docs/images
swift scripts/icon.swift docs/brand/mirrorman-mark.png .build/Readme.iconset
swiftc -D SIDEFLIP_DOCS App/*.swift scripts/render-readme.swift -o .build/render-readme
.build/render-readme docs/images .build/Readme.iconset/icon_256x256.png
