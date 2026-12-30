#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/scripts/build-app.sh" "$@"

DEST_DIR="$HOME/Library/Input Methods"
DEST_APP="$DEST_DIR/RimeLiquid.app"

mkdir -p "$DEST_DIR"

echo "==> Stopping existing RimeLiquidIME (if running)..."
pkill -x RimeLiquidIME 2>/dev/null || true

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
cp -R "$ROOT/dist/RimeLiquid.app" "$DEST_APP"

echo "==> Registering & enabling Text Input Source..."
if "$DEST_APP/Contents/MacOS/RimeLiquidIME" --install; then
  echo "==> Rime Liquid installed & enabled! Switch to 'Rime Liquid' from your input source menu."
else
  echo "!! Registration returned non-zero. On first install, open System Settings -> Keyboard -> Input Sources -> Edit -> Add 'Rime Liquid' (or log out and back in)." >&2
fi
