#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
USER_APP="$HOME/Library/Input Methods/Chime.app"
SYS_APP="/Library/Input Methods/Chime.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> Disabling Chime Text Input Sources..."
HELPER_BIN=""
if [[ -x "$SYS_APP/Contents/MacOS/Chime" ]]; then
  HELPER_BIN="$SYS_APP/Contents/MacOS/Chime"
elif [[ -x "$USER_APP/Contents/MacOS/Chime" ]]; then
  HELPER_BIN="$USER_APP/Contents/MacOS/Chime"
elif [[ -x "$ROOT/dist/Chime.app/Contents/MacOS/Chime" ]]; then
  HELPER_BIN="$ROOT/dist/Chime.app/Contents/MacOS/Chime"
fi
if [[ -n "$HELPER_BIN" ]]; then
  "$HELPER_BIN" --uninstall || true
fi

echo "==> Stopping Chime processes..."
pkill -x Chime 2>/dev/null || true
pkill -x ChimePreferences 2>/dev/null || true
sleep 0.3

echo "==> Unregistering from LaunchServices & removing app bundle..."
"$LSREGISTER" -u "$USER_APP" 2>/dev/null || true
"$LSREGISTER" -u "$SYS_APP" 2>/dev/null || true
"$LSREGISTER" -u "$ROOT/dist/Chime.app" 2>/dev/null || true
rm -rf "$USER_APP"
if [[ -d "$SYS_APP" ]]; then
  echo "==> Removing system installation ($SYS_APP) requires administrator privileges..."
  sudo rm -rf "$SYS_APP"
fi

echo "==> Refreshing macOS input menu services..."
killall TextInputMenuAgent TextInputSwitcher 2>/dev/null || true

echo "==> Chime (清韵) cleanly uninstalled."
