#!/bin/bash
# ./build.sh          build build/Harf.app (runs on Apple silicon and Intel Macs)
# ./build.sh test     run the shared typing tests
# ./build.sh test-speech   check dictation on speech made with macOS voices (English, Russian)
# ./build.sh install  build, copy to /Applications and open it
# ./build.sh dmg      build dist/Harf-<version>.dmg to share. With a Developer ID certificate
#                     and NOTARY_PROFILE set (see README), it is also notarized by Apple.
# ADHOC=1 ./build.sh dmg   sign with no certificate, for a build you share without a Developer ID.
# Dictation needs Rust (https://rustup.rs) and, the first time, internet to fetch tinyasr.
set -euo pipefail
cd "$(dirname "$0")"
SHARED=../shared
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)

source ../shared/tinyasr.sh # fetch_tinyasr, build_tinyasr, $TINYASR, $SPEECH_MODELS, $MODELS
rust_target() { [[ "$1" == arm64 ]] && echo aarch64-apple-darwin || echo x86_64-apple-darwin; }

if [[ "${1:-}" == "test" ]]; then
  mkdir -p build
  swiftc -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
    Sources/Engine.swift Sources/Strings.swift Sources/Convert.swift Sources/SpeechText.swift Tests/main.swift \
    -o build/harf-tests
  exec build/harf-tests "$SHARED/profiles.json" "$SHARED/typing-tests.json" "$SHARED/strings.json"
fi

# Builds Harf's speech helper (Speech/) for one chip: arm64 or x86_64.
build_helper() {
  local TARGET
  TARGET=$(rust_target "$1")
  build_tinyasr "$TARGET"
  swiftc -O -swift-version 5 -target "$1-apple-macos13.0" -import-objc-header Speech/tinyasr-bridge.h \
    -Xcc -I"$TINYASR/include" Speech/*.swift Sources/SpeechText.swift \
    "$TINYASR/target/$TARGET/release/libtinyasr.a" -o "build/harf-speech-$1" # static: the helper stands alone
}

if [[ "${1:-}" == "test-speech" ]]; then
  fetch_tinyasr
  TARGET=$(rust_target "$(uname -m)")
  build_tinyasr "$TARGET"
  build_helper "$(uname -m)"
  swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" -import-objc-header Speech/tinyasr-bridge.h \
    -Xcc -I"$TINYASR/include" Speech/Recognizer.swift Sources/SpeechText.swift Tests/speech/main.swift \
    "$TINYASR/target/$TARGET/release/libtinyasr.a" -o build/harf-speech-tests
  # macOS has English and Russian voices but no Uzbek one: Uzbek is checked by speaking to Harf.
  say -v Samantha -o build/speech-en.aiff "Hello, this is a test of speech recognition. The weather in Tashkent is sunny today."
  say -v Milena -o build/speech-ru.aiff "Привет! Сегодня в Ташкенте солнечная погода, и мы проверяем распознавание речи."
  for LANG_ in en ru; do afconvert -f WAVE -d LEF32@16000 -c 1 "build/speech-$LANG_.aiff" "build/speech-$LANG_.wav"; done
  HARF_SPEECH_HELPER="build/harf-speech-$(uname -m)" exec build/harf-speech-tests "$SPEECH_MODELS" \
    "en=build/speech-en.wav=hello,test,speech,recognition,weather,tashkent,sunny" \
    "ru=build/speech-ru.wav=привет,сегодня,ташкенте,погода,распознавание"
fi

APP=build/Harf.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp "$SHARED/profiles.json" "$APP/Contents/Resources/profiles.json"
cp "$SHARED/strings.json" "$APP/Contents/Resources/strings.json" # menus and windows in each language
cp ../icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" # made by icon/make-icons.sh
fetch_tinyasr
mkdir -p "$APP/Contents/Resources/Models" "$APP/Contents/Resources/Licenses"
for MODEL in $MODELS; do cp "$SPEECH_MODELS/$MODEL" "$APP/Contents/Resources/Models/"; done
# GPL-3.0 for Harf and tinyasr; the notices for Silero VAD and the training data.
cp ../LICENSE "$APP/Contents/Resources/Licenses/LICENSE"
cp ../THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/Licenses/THIRD-PARTY-NOTICES.md"

# One app for both Apple silicon and Intel Macs. Speech recognition runs in a helper next to Harf, with tinyasr
# linked in: it quits when not needed, and the memory of the speech models goes with it.
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target "$ARCH-apple-macos13.0" Sources/*.swift -o "build/Harf-$ARCH"
  build_helper "$ARCH"
done
lipo -create build/Harf-arm64 build/Harf-x86_64 -output "$APP/Contents/MacOS/Harf"
lipo -create build/harf-speech-arm64 build/harf-speech-x86_64 -output "$APP/Contents/MacOS/harf-speech"
rm build/Harf-arm64 build/Harf-x86_64 build/harf-speech-arm64 build/harf-speech-x86_64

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
# The helper is signed first, as part of the app; it needs no entitlements (Harf records, the helper only listens).
if [[ -n "$DEVELOPER_ID" ]]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP/Contents/MacOS/harf-speech"
  codesign --force --options runtime --timestamp --entitlements Harf.entitlements --sign "$DEVELOPER_ID" "$APP"
  echo "Signed with Developer ID"
elif [[ -n "$DEVELOPMENT" ]]; then
  codesign --force --sign "$DEVELOPMENT" "$APP/Contents/MacOS/harf-speech"
  codesign --force --entitlements Harf.entitlements --sign "$DEVELOPMENT" "$APP"
  echo "Signed with Apple Development certificate"
else
  codesign --force --sign - "$APP/Contents/MacOS/harf-speech"
  codesign --force --entitlements Harf.entitlements --sign - "$APP"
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
  RW=build/Harf-rw.dmg
  rm -rf "$STAGE" "$DMG" "$RW"
  mkdir -p "$STAGE/.background" dist
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications" # drag Harf onto this to install
  cp ../icon/installer-background.tiff "$STAGE/.background/background.tiff" # made by icon/make-icons.sh

  # Lay out the window people see when they open the disk image: its size, the icon size, the
  # background picture and where the two icons sit (they must match icon/IconGenerator.swift).
  # Finder saves this in the image's hidden .DS_Store. The first time, macOS asks whether your
  # terminal may control Finder: allow it, or the layout step fails.
  # The layout remembers where the disk was opened, so it must open as /Volumes/Harf <version>.
  if [[ -e "/Volumes/Harf $VERSION" ]]; then
    echo "Eject the disk \"Harf $VERSION\" in Finder first, then run this again"
    exit 1
  fi
  hdiutil create -quiet -volname "Harf $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$RW"
  rm -rf "$STAGE"
  MOUNT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk -F'\t' '/\/Volumes\// {print $NF}')
  osascript - "$MOUNT" <<'APPLESCRIPT'
on run argv
  set theVolume to (POSIX file (item 1 of argv)) as alias
  tell application "Finder"
    open theVolume
    set theWindow to container window of folder theVolume
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set pathbar visible of theWindow to false
    -- 660×360 for the picture plus 28 for the title bar
    set bounds of theWindow to {200, 120, 860, 508}
    set viewOptions to icon view options of theWindow
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff" of folder theVolume
    set position of item "Harf.app" of folder theVolume to {165, 215}
    set position of item "Applications" of folder theVolume to {495, 215}
    update folder theVolume without registering applications
    delay 2
    close theWindow
  end tell
end run
APPLESCRIPT
  for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -f "$MOUNT/.DS_Store" ]] && break; sleep 1; done
  [[ -f "$MOUNT/.DS_Store" ]] || { echo "Finder did not save the window layout"; hdiutil detach -quiet "$MOUNT"; exit 1; }
  sync
  hdiutil detach -quiet "$MOUNT" || { sleep 2; hdiutil detach -quiet -force "$MOUNT"; }
  hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
  rm -f "$RW"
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
