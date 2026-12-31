#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_APP="$HOME/Library/Input Methods/RimeLiquid.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> Disabling RimeLiquid Text Input Sources..."
HELPER_BIN=""
if [[ -x "$ROOT/dist/RimeLiquid.app/Contents/MacOS/Chime" ]]; then
  HELPER_BIN="$ROOT/dist/RimeLiquid.app/Contents/MacOS/Chime"
elif [[ -x "$DEST_APP/Contents/MacOS/Chime" ]]; then
  HELPER_BIN="$DEST_APP/Contents/MacOS/Chime"
elif [[ -x "$DEST_APP/Contents/MacOS/RimeLiquidIME" ]]; then
  HELPER_BIN="$DEST_APP/Contents/MacOS/RimeLiquidIME"
fi
if [[ -n "$HELPER_BIN" ]]; then
  "$HELPER_BIN" --uninstall || true
fi

echo "==> Stopping Chime processes..."
pkill -x Chime 2>/dev/null || true
pkill -x ChimePreferences 2>/dev/null || true
pkill -x RimeLiquidIME 2>/dev/null || true
pkill -x LiquidPreview 2>/dev/null || true
sleep 0.3

echo "==> Unregistering from LaunchServices & removing app bundle..."
"$LSREGISTER" -u "$DEST_APP" 2>/dev/null || true
"$LSREGISTER" -u "$ROOT/dist/RimeLiquid.app" 2>/dev/null || true
rm -rf "$DEST_APP"

echo "==> Refreshing macOS input menu services..."
killall TextInputMenuAgent TextInputSwitcher 2>/dev/null || true

echo "==> Chime (清韵) cleanly uninstalled."
