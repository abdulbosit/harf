#!/bin/bash
# ./build.sh          build build/Harf.app (runs on Apple silicon and Intel Macs)
# ./build.sh test     run the shared typing tests
# ./build.sh install  build, copy to /Applications and open it
# ./build.sh dmg      build dist/Harf-<version>.dmg to share. With a Developer ID certificate
#                     and NOTARY_PROFILE set (see README), it is also notarized by Apple.
# ADHOC=1 ./build.sh dmg   sign with no certificate, for a build you share without a Developer ID.
set -euo pipefail
cd "$(dirname "$0")"
SHARED=../shared
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)

if [[ "${1:-}" == "test" ]]; then
  mkdir -p build
  swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
    Sources/Engine.swift Sources/Strings.swift Tests/main.swift -o build/harf-tests
  exec build/harf-tests "$SHARED/profiles.json" "$SHARED/typing-tests.json" "$SHARED/strings.json"
fi

APP=build/Harf.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp "$SHARED/profiles.json" "$APP/Contents/Resources/profiles.json"
cp "$SHARED/strings.json" "$APP/Contents/Resources/strings.json" # menus and windows in each language
cp ../icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" # made by icon/make-icons.sh

# One app for both Apple silicon and Intel Macs.
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target "$ARCH-apple-macos13.0" \
    Sources/*.swift -o "build/Harf-$ARCH"
done
lipo -create build/Harf-arm64 build/Harf-x86_64 -output "$APP/Contents/MacOS/Harf"
rm build/Harf-arm64 build/Harf-x86_64

# Signing, best first:
#  - Developer ID Application: other people's Macs open it without warnings (once notarized).
#  - Apple Development: fine on your own Macs, and macOS keeps the Accessibility permission across rebuilds.
#  - ad-hoc: works, but the Accessibility permission resets on every rebuild.
# ADHOC=1 skips your certificates. Use it for a build you share without a Developer ID: an Apple
# Development signature carries your name, and other Macs warn about it just the same.
CERTS=""
[[ -n "${ADHOC:-}" ]] || CERTS=$(security find-identity -v -p codesigning 2>/dev/null || true)
DEVELOPER_ID=$(awk '/Developer ID Application/ {print $2; exit}' <<<"$CERTS")
DEVELOPMENT=$(awk '/Apple Development/ {print $2; exit}' <<<"$CERTS")
if [[ -n "$DEVELOPER_ID" ]]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
  echo "Signed with Developer ID"
elif [[ -n "$DEVELOPMENT" ]]; then
  codesign --force --sign "$DEVELOPMENT" "$APP"
  echo "Signed with Apple Development certificate"
else
  codesign --force --sign - "$APP"
  if [[ -n "${ADHOC:-}" ]]; then echo "Signed ad-hoc (ADHOC=1)"; else echo "Signed ad-hoc (no certificate found)"; fi
fi
echo "Built $APP"

case "${1:-}" in
install)
  DEST=/Applications
  [[ -w "$DEST" ]] || DEST="$HOME/Applications"
  mkdir -p "$DEST"
  pkill -x Harf 2>/dev/null || true
  rm -rf "$DEST/Harf.app"
  cp -R "$APP" "$DEST/"
  echo "Installed to $DEST/Harf.app"
  open "$DEST/Harf.app"
  ;;
dmg)
  DMG="dist/Harf-$VERSION.dmg"
  STAGE=build/dmg
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE" dist
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications" # drag Harf onto this to install
  hdiutil create -quiet -volname "Harf $VERSION" -srcfolder "$STAGE" -format UDZO "$DMG"
  rm -rf "$STAGE"
  if [[ -n "$DEVELOPER_ID" ]]; then
    codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
      xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$DMG"
      echo "Notarized $DMG"
    else
      echo "Signed but not notarized: set NOTARY_PROFILE to notarize (see README)"
    fi
  else
    echo "Not notarized: other Macs will warn before opening it (needs a Developer ID certificate)"
  fi
  echo "Built mac/$DMG"
  ;;
esac
