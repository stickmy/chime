#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="release"
UNIVERSAL=false
APP_NAME="RimeLiquid"
VERSION=""
BUILD_NUMBER=""
SIGN_IDENTITY="-"
BUNDLE_RIME_DATA=true

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--debug) CONFIG="debug"; shift ;;
    -r|--release) CONFIG="release"; shift ;;
    --universal) UNIVERSAL=true; shift ;;
    --app-name) APP_NAME="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --build-number) BUILD_NUMBER="$2"; shift 2 ;;
    --sign-identity) SIGN_IDENTITY="$2"; shift 2 ;;
    --skip-rime-data) BUNDLE_RIME_DATA=false; shift ;;
    *)
      echo "Usage: $0 [--debug|-d|--release|-r] [--universal] [--app-name <Name>] [--version <semver>] [--build-number <n>] [--sign-identity <identity>] [--skip-rime-data]" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$ROOT/Vendor/librime/lib/librime.1.dylib" ]]; then
  "$ROOT/scripts/fetch-librime.sh"
fi

if [[ "$BUNDLE_RIME_DATA" == true && ! -f "$ROOT/Vendor/rime-ice/default.yaml" ]]; then
  "$ROOT/scripts/fetch-rime-data.sh"
fi

ARCH_FLAGS=()
if [[ "$UNIVERSAL" == true ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
  echo "==> Building ${APP_NAME} ($CONFIG, universal arm64 + x86_64)..."
else
  echo "==> Building ${APP_NAME} ($CONFIG)..."
fi

cd "$ROOT"
swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" --product RimeLiquidIME
swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" --product LiquidPreview

BIN_DIR="$(swift build -c "$CONFIG" "${ARCH_FLAGS[@]}" --show-bin-path)"
APP_DIR="$ROOT/dist/${APP_NAME}.app"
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

# Bundle built-in rime-ice dictionaries so brand-new users work out of the box with zero Rime setup
if [[ "$BUNDLE_RIME_DATA" == true && -d "$ROOT/Vendor/rime-ice" ]]; then
  mkdir -p "$APP_DIR/Contents/Resources/RimeShared"
  cp -R "$ROOT/Vendor/rime-ice/." "$APP_DIR/Contents/Resources/RimeShared/"
fi

# Bundle LiquidPreview as its own nested helper app with an independent CFBundleIdentifier
# so launching Preferences never collides with the IME's LaunchServices registration.
cp "$ROOT/Resources/Preferences-Info.plist" "$PREFS_APP/Contents/Info.plist"
cp "$BIN_DIR/LiquidPreview" "$PREFS_APP/Contents/MacOS/LiquidPreview"

# Stamp version metadata when provided (used by tag-triggered release CI)
if [[ -n "$VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_DIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PREFS_APP/Contents/Info.plist"
fi
if [[ -n "$BUILD_NUMBER" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_DIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PREFS_APP/Contents/Info.plist"
fi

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

# Code signing (inside-out: plugins -> librime -> Preferences helper -> main IME app)
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc signing ${APP_NAME}.app..."
  for dylib in "$APP_DIR/Contents/Frameworks/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/librime.1.dylib"; do
    codesign --force --sign - "$dylib"
  done
  codesign --force --sign - "$PREFS_APP"
  codesign --force --sign - "$APP_DIR"
else
  echo "==> Signing ${APP_NAME}.app with Hardened Runtime ($SIGN_IDENTITY)..."
  ENTITLEMENTS="$ROOT/Resources/Chime.entitlements"
  for dylib in "$APP_DIR/Contents/Frameworks/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/librime.1.dylib"; do
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dylib"
  done
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$PREFS_APP"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

codesign --verify --deep --strict "$APP_DIR"
echo "==> Built: $APP_DIR"
