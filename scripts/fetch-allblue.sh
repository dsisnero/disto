#!/usr/bin/env bash
# Fetch/refresh the ALLBlue C11 library and build the callback shim.
#
# Linux x86_64/aarch64 and macOS universal are supported by the prebuilt
# releases. Set ALLBLUE_VERSION to override the pinned version.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${ALLBLUE_VERSION:-0.2.10}"
DEST="$ROOT/vendor/allblue"

case "$(uname -s)/$(uname -m)" in
  Linux/x86_64)          ASSET="allblue-v${VERSION}-linux-x86_64-gnu.tar.gz" ;;
  Linux/aarch64|Linux/arm64) ASSET="allblue-v${VERSION}-linux-aarch64-gnu.tar.gz" ;;
  Darwin/*)              ASSET="allblue-v${VERSION}-macos-universal.tar.gz" ;;
  *)
    echo "unsupported platform: $(uname -s)/$(uname -m)" >&2
    exit 1
    ;;
esac

if [ ! -f "$DEST/lib/liballblue.so" ] && [ ! -f "$DEST/lib/liballblue.dylib" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  echo "fetching $ASSET"
  curl -fsSL -A "Mozilla/5.0" -o "$tmp/$ASSET" \
    "https://github.com/fewensa/allblue/releases/download/v${VERSION}/${ASSET}"
  mkdir -p "$DEST"
  tar xzf "$tmp/$ASSET" -C "$DEST"
fi

# Discovery callbacks stay in C so Crystal never executes on an allblue
# driver thread.
cc -O2 -fPIC -I"$DEST/include" -c "$ROOT/shims/allblue_shim.c" -o "$DEST/lib/allblue_shim.o"
ar rcs "$DEST/lib/liballblue_shim.a" "$DEST/lib/allblue_shim.o"

echo "allblue ${VERSION} ready in $DEST"
