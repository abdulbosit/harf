#!/bin/bash
# Builds Harf for Windows. Works on Windows (Git Bash), macOS or Linux with the .NET SDK.
# ./build.sh          build dist/Harf.exe
# ./build.sh test     run shared/typing-tests.json against the C# engine
set -euo pipefail
cd "$(dirname "$0")"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1

if [[ "${1:-}" == "test" ]]; then
  exec dotnet run --project Tests -c Release -- ../shared/profiles.json ../shared/typing-tests.json
fi

source ../shared/tinyasr.sh # fetch_tinyasr, build_tinyasr, $TINYASR, $SPEECH_MODELS, $MODELS

# Checks dictation's speech code (Core/Speech.cs) on a Mac, with tinyasr built for the Mac: run mac/build.sh
# test-speech first, which makes the English and Russian recordings.
if [[ "${1:-}" == "test-speech" ]]; then
  fetch_tinyasr
  TARGET=$( [[ "$(uname -m)" == arm64 ]] && echo aarch64-apple-darwin || echo x86_64-apple-darwin )
  build_tinyasr "$TARGET" cdylib
  dotnet build Tests -c Release -o build/tests -v quiet -nologo
  cp "$TINYASR/target/$TARGET/release/libtinyasr.dylib" build/tests/
  exec dotnet build/tests/harf-tests.dll ../shared/profiles.json ../shared/typing-tests.json \
    "$SPEECH_MODELS" ../mac/build/speech-en.wav ../mac/build/speech-ru.wav
fi

# Dictation: tinyasr.dll and the models (gzipped) go into Harf.exe, which unpacks them the first time someone
# dictates. On Windows the DLL is built with Rust's own toolchain; elsewhere it needs MinGW-w64 as the linker
# (macOS: brew install mingw-w64). Without it, Harf.exe is built without dictation.
SPEECH=build/speech
rm -rf "$SPEECH"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) DLL_TARGET=x86_64-pc-windows-msvc ;;
  *) DLL_TARGET=x86_64-pc-windows-gnu ;;
esac
if [[ "$DLL_TARGET" == *msvc || -n "$(command -v x86_64-w64-mingw32-gcc)" ]]; then
  fetch_tinyasr
  export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=x86_64-w64-mingw32-gcc
  build_tinyasr "$DLL_TARGET" cdylib
  mkdir -p "$SPEECH"
  cp "$TINYASR/target/$DLL_TARGET/release/tinyasr.dll" "$SPEECH/"
  for MODEL in $MODELS; do cp "$TINYASR/models/$MODEL.gz" "$SPEECH/"; done
else
  echo "No MinGW-w64 linker (x86_64-w64-mingw32-gcc): building Harf.exe without dictation"
fi

dotnet build Harf/Harf.csproj -c Release -o build/Harf
mkdir -p dist
cp build/Harf/Harf.exe dist/Harf.exe
echo "Built windows/dist/Harf.exe"
