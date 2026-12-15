#!/bin/bash
# Regenerates icon/AppIcon.icns (Mac), icon/Harf.ico (Windows) and the Mac installer window
# background icon/installer-background.tiff from IconGenerator.swift.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -O -swift-version 5 IconGenerator.swift -o build/icon-generator
build/icon-generator build
iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
cp build/Harf.ico Harf.ico
cp build/Harf-mac-1024.png preview.png
# One file with the 1x and Retina pictures; Finder picks the right one.
tiffutil -cathidpicheck build/installer-background.png build/installer-background@2x.png -out installer-background.tiff
echo "Wrote icon/AppIcon.icns, icon/Harf.ico, icon/preview.png and icon/installer-background.tiff"
