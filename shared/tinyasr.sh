# Dictation runs tinyasr (https://github.com/dkaraush/tinyasr, GPL-3.0-or-later) on the computer itself. Its source
# and the models Harf uses are fetched once at a fixed commit into build/ at the top of the project, where the Mac and
# Windows builds share them. Sourced by mac/build.sh and windows/build.sh.
HARF_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TINYASR_COMMIT=fcb04d3b46fde69a6f73461a75567f94d613f0f9
TINYASR="$HARF_ROOT/build/tinyasr"
SPEECH_MODELS="$HARF_ROOT/build/models"
MODELS="uz.tzf en-ru-uk.tzf silero_vad.onnx tinylid.bin" # Uzbek; English, Russian and Ukrainian; voice; which language
export PATH="$HOME/.cargo/bin:$PATH"

fetch_tinyasr() {
  if [[ "$(git -C "$TINYASR" rev-parse HEAD 2>/dev/null || true)" != "$TINYASR_COMMIT" ]]; then
    rm -rf "$TINYASR"
    git clone -q --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr.git "$TINYASR"
    git -C "$TINYASR" checkout -q "$TINYASR_COMMIT"
  fi
  # Only what Harf needs: the repository holds models for 75 languages (about 1.5 GB).
  for MODEL in $MODELS; do
    if [[ ! -f "$TINYASR/models/$MODEL.gz" ]]; then
      git -C "$TINYASR" sparse-checkout set --no-cone /Cargo.toml /LICENSE /src/ /include/ $(printf '/models/%s.gz ' $MODELS)
      break
    fi
  done
  mkdir -p "$SPEECH_MODELS"
  for MODEL in $MODELS; do
    [[ "$SPEECH_MODELS/$MODEL" -nt "$TINYASR/models/$MODEL.gz" ]] || gunzip -c "$TINYASR/models/$MODEL.gz" > "$SPEECH_MODELS/$MODEL"
  done
}

# Builds tinyasr for a Rust target: build_tinyasr <target> [staticlib|cdylib] (default: the static library).
build_tinyasr() {
  command -v cargo >/dev/null || { echo "Dictation needs Rust to build Harf: install it from https://rustup.rs"; exit 1; }
  rustup target add "$1" >/dev/null 2>&1 || true
  (cd "$TINYASR" && MACOSX_DEPLOYMENT_TARGET=13.0 cargo rustc -q --release --features c-api --target "$1" \
    --crate-type "${2:-staticlib}")
}
