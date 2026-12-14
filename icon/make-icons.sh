#!/bin/bash
# Regenerates icon/AppIcon.icns (Mac) and icon/Harf.ico (Windows) from IconGenerator.swift.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -O -swift-version 5 IconGenerator.swift -o build/icon-generator
build/icon-generator build
iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
cp build/Harf.ico Harf.ico
cp build/Harf-mac-1024.png preview.png
echo "Wrote icon/AppIcon.icns, icon/Harf.ico and icon/preview.png"
