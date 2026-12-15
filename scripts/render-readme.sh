#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build docs/images
swiftc -D SIDEFLIP_DOCS App/*.swift scripts/render-readme.swift -o .build/render-readme
.build/render-readme docs/images
