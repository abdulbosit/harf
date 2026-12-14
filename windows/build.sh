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

dotnet build Harf/Harf.csproj -c Release -o build/Harf
mkdir -p dist
cp build/Harf/Harf.exe dist/Harf.exe
echo "Built windows/dist/Harf.exe"
