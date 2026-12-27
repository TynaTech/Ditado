#!/bin/bash
# Downloads the pinned whisper.cpp framework and the Silero voice detector into Vendor/, then generates the Xcode project.
# Downloads are cached in ~/Library/Caches/Ditado and checked against their SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."
CACHE="$HOME/Library/Caches/Ditado"
mkdir -p "$CACHE" Vendor

fetch() { # <file> <sha256> <url>
  if ! echo "$2  $CACHE/$1" | shasum -a 256 -c - >/dev/null 2>&1; then
    curl -fL --progress-bar -o "$CACHE/$1" "$3"
    echo "$2  $CACHE/$1" | shasum -a 256 -c -
  fi
}

fetch whisper-b5907-xcframework.zip 2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c \
  https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-b5907-xcframework.zip
fetch ggml-silero-v6.2.0.bin 2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987 \
  https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin

if [ ! -d Vendor/whisper.xcframework ]; then
  stage=$(mktemp -d)
  ditto -x -k "$CACHE/whisper-b5907-xcframework.zip" "$stage"
  mv "$stage/build-apple/whisper.xcframework" Vendor/
  rm -rf "$stage"
fi
cp "$CACHE/ggml-silero-v6.2.0.bin" Vendor/
xcodegen generate --quiet
