#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="release"

for arg in "$@"; do
  case "$arg" in
    -d|--debug) CONFIG="debug" ;;
    -r|--release) CONFIG="release" ;;
    *)
      echo "Usage: $0 [--debug|-d | --release|-r]" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$ROOT/Vendor/librime/lib/librime.1.dylib" ]]; then
  "$ROOT/scripts/fetch-librime.sh"
fi

echo "==> Building RimeLiquid ($CONFIG)..."
cd "$ROOT"
swift build -c "$CONFIG" --product RimeLiquidIME
swift build -c "$CONFIG" --product LiquidPreview

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP_DIR="$ROOT/dist/RimeLiquid.app"
PREFS_APP="$APP_DIR/Contents/Helpers/RimeLiquidPreferences.app"

rm -rf "$APP_DIR"
mkdir -p \
  "$APP_DIR/Contents/MacOS" \
  "$APP_DIR/Contents/Frameworks/rime-plugins" \
  "$APP_DIR/Contents/Resources" \
  "$PREFS_APP/Contents/MacOS"

cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/Resources/menu-icon.pdf" "$APP_DIR/Contents/Resources/menu-icon.pdf"
cp "$ROOT/Resources/menu-icon.png" "$APP_DIR/Contents/Resources/menu-icon.png"
cp -R "$ROOT/Resources/zh-Hans.lproj" "$APP_DIR/Contents/Resources/zh-Hans.lproj"
cp -R "$ROOT/Resources/en.lproj" "$APP_DIR/Contents/Resources/en.lproj"
cp "$BIN_DIR/RimeLiquidIME" "$APP_DIR/Contents/MacOS/RimeLiquidIME"

# Bundle LiquidPreview as its own nested helper app with an independent CFBundleIdentifier
# so launching Preferences never collides with the IME's LaunchServices registration.
cp "$ROOT/Resources/Preferences-Info.plist" "$PREFS_APP/Contents/Info.plist"
cp "$BIN_DIR/LiquidPreview" "$PREFS_APP/Contents/MacOS/LiquidPreview"

# Bundle librime and plugins inside Contents/Frameworks (dereference symlink so bundle is portable)
cp -L "$ROOT/Vendor/librime/lib/librime.1.dylib" "$APP_DIR/Contents/Frameworks/librime.1.dylib"
if [[ -d "$ROOT/Vendor/librime/lib/rime-plugins" ]]; then
  cp -L "$ROOT/Vendor/librime/lib/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/rime-plugins/"
fi

# Strip local development rpath and wire helper app to parent bundle's Frameworks
DEV_RPATH="$ROOT/Vendor/librime/lib"
install_name_tool -delete_rpath "$DEV_RPATH" "$APP_DIR/Contents/MacOS/RimeLiquidIME" 2>/dev/null || true
install_name_tool -delete_rpath "$DEV_RPATH" "$PREFS_APP/Contents/MacOS/LiquidPreview" 2>/dev/null || true
install_name_tool -add_rpath "@executable_path/../../../../Frameworks" "$PREFS_APP/Contents/MacOS/LiquidPreview" 2>/dev/null || true

echo "==> Ad-hoc signing RimeLiquid.app..."
for dylib in "$APP_DIR/Contents/Frameworks/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/librime.1.dylib"; do
  codesign --force --sign - "$dylib"
done
codesign --force --sign - "$PREFS_APP"
codesign --force --sign - "$APP_DIR"

echo "==> Built: $APP_DIR"
