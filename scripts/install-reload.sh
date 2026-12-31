#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/scripts/build-app.sh" "$@"

DEST_DIR="$HOME/Library/Input Methods"
DEST_APP="$DEST_DIR/RimeLiquid.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

mkdir -p "$DEST_DIR"

echo "==> Stopping existing Chime processes (if running)..."
pkill -x Chime 2>/dev/null || true
pkill -x ChimePreferences 2>/dev/null || true
pkill -x RimeLiquidIME 2>/dev/null || true
pkill -x LiquidPreview 2>/dev/null || true
sleep 0.3

echo "==> Syncing in-place to $DEST_APP..."
mkdir -p "$DEST_APP"
rsync -a --delete "$ROOT/dist/RimeLiquid.app/" "$DEST_APP/"

# Keep LaunchServices strictly pointing at ~/Library/Input Methods/RimeLiquid.app
"$LSREGISTER" -u "$ROOT/dist/RimeLiquid.app" 2>/dev/null || true
"$LSREGISTER" -f "$DEST_APP" 2>/dev/null || true

echo "==> Registering & enabling Text Input Source..."
if "$DEST_APP/Contents/MacOS/Chime" --install; then
  echo "==> Launching Chime..."
  open -g "$DEST_APP"
  echo "==> Chime (清韵) installed & running! Switch to '清韵' / 'Chime' from your input source menu."
else
  echo "!! Registration returned non-zero. On first install, open System Settings -> Keyboard -> Input Sources -> Edit -> Add '清韵' / 'Chime' (or log out and back in)." >&2
fi
