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
SPARKLE_PUBLIC_KEY=""
SPARKLE_FEED_URL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -d|--debug) CONFIG="debug"; shift ;;
    -r|--release) CONFIG="release"; shift ;;
    --universal) UNIVERSAL=true; shift ;;
    --app-name) APP_NAME="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --build-number) BUILD_NUMBER="$2"; shift 2 ;;
    --sign-identity) SIGN_IDENTITY="$2"; shift 2 ;;
    --sparkle-public-key) SPARKLE_PUBLIC_KEY="$2"; shift 2 ;;
    --feed-url) SPARKLE_FEED_URL="$2"; shift 2 ;;
    --skip-rime-data) BUNDLE_RIME_DATA=false; shift ;;
    *)
      echo "Usage: $0 [--debug|-d|--release|-r] [--universal] [--app-name <Name>] [--version <semver>] [--build-number <ver>] [--sign-identity <identity>] [--sparkle-public-key <base64>] [--feed-url <url>] [--skip-rime-data]" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$ROOT/Vendor/librime/lib/librime.1.dylib" ]]; then
  "$ROOT/scripts/fetch-librime.sh"
fi

if [[ ! -d "$ROOT/Vendor/Sparkle/Sparkle.framework/Versions/Current" ]]; then
  "$ROOT/scripts/fetch-sparkle.sh"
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
PREFS_APP="$APP_DIR/Contents/Helpers/ChimePreferences.app"

rm -rf "$APP_DIR"
mkdir -p \
  "$APP_DIR/Contents/MacOS" \
  "$APP_DIR/Contents/Frameworks/rime-plugins" \
  "$APP_DIR/Contents/Resources" \
  "$PREFS_APP/Contents/MacOS" \
  "$PREFS_APP/Contents/Resources"

cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/menu-icon.pdf" "$APP_DIR/Contents/Resources/menu-icon.pdf"
cp "$ROOT/Resources/menu-icon.png" "$APP_DIR/Contents/Resources/menu-icon.png"
cp -R "$ROOT/Resources/zh-Hans.lproj" "$APP_DIR/Contents/Resources/zh-Hans.lproj"
cp -R "$ROOT/Resources/en.lproj" "$APP_DIR/Contents/Resources/en.lproj"
cp "$BIN_DIR/RimeLiquidIME" "$APP_DIR/Contents/MacOS/Chime"

# Bundle built-in rime-ice dictionaries so brand-new users work out of the box with zero Rime setup
if [[ "$BUNDLE_RIME_DATA" == true && -d "$ROOT/Vendor/rime-ice" ]]; then
  mkdir -p "$APP_DIR/Contents/Resources/RimeShared"
  cp -R "$ROOT/Vendor/rime-ice/." "$APP_DIR/Contents/Resources/RimeShared/"
fi

# Bundle ChimePreferences as its own nested helper app with an independent CFBundleIdentifier
# so launching Preferences never collides with the IME's LaunchServices registration.
cp "$ROOT/Resources/Preferences-Info.plist" "$PREFS_APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$PREFS_APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT/Resources/Preferences-zh-Hans.lproj" "$PREFS_APP/Contents/Resources/zh-Hans.lproj"
cp -R "$ROOT/Resources/Preferences-en.lproj" "$PREFS_APP/Contents/Resources/en.lproj"
cp "$BIN_DIR/LiquidPreview" "$PREFS_APP/Contents/MacOS/ChimePreferences"

# Stamp version & Sparkle metadata when provided (used by tag-triggered release CI)
if [[ -n "$VERSION" ]]; then
  EFFECTIVE_BUILD="${BUILD_NUMBER:-$VERSION}"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_DIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PREFS_APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $EFFECTIVE_BUILD" "$APP_DIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $EFFECTIVE_BUILD" "$PREFS_APP/Contents/Info.plist"
elif [[ -n "$BUILD_NUMBER" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_DIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PREFS_APP/Contents/Info.plist"
fi

if [[ -n "$SPARKLE_PUBLIC_KEY" ]]; then
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $SPARKLE_PUBLIC_KEY" "$APP_DIR/Contents/Info.plist"
fi
if [[ -n "$SPARKLE_FEED_URL" ]]; then
  /usr/libexec/PlistBuddy -c "Set :SUFeedURL $SPARKLE_FEED_URL" "$APP_DIR/Contents/Info.plist"
fi

# Bundle librime, plugins, and Sparkle.framework inside Contents/Frameworks
cp -L "$ROOT/Vendor/librime/lib/librime.1.dylib" "$APP_DIR/Contents/Frameworks/librime.1.dylib"
if [[ -d "$ROOT/Vendor/librime/lib/rime-plugins" ]]; then
  cp -L "$ROOT/Vendor/librime/lib/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/rime-plugins/"
fi
cp -a "$ROOT/Vendor/Sparkle/Sparkle.framework" "$APP_DIR/Contents/Frameworks/Sparkle.framework"

# Strip local development rpaths and wire helper app to parent bundle's Frameworks
DEV_RPATH="$ROOT/Vendor/librime/lib"
DEV_SPARKLE_RPATH="$ROOT/Vendor/Sparkle"
install_name_tool -delete_rpath "$DEV_RPATH" "$APP_DIR/Contents/MacOS/Chime" 2>/dev/null || true
install_name_tool -delete_rpath "$DEV_SPARKLE_RPATH" "$APP_DIR/Contents/MacOS/Chime" 2>/dev/null || true
install_name_tool -delete_rpath "$DEV_RPATH" "$PREFS_APP/Contents/MacOS/ChimePreferences" 2>/dev/null || true
install_name_tool -add_rpath "@executable_path/../../../../Frameworks" "$PREFS_APP/Contents/MacOS/ChimePreferences" 2>/dev/null || true

# Code signing (inside-out: plugins -> librime -> Sparkle nested components -> Preferences helper -> main IME app)
SPARKLE_FW="$APP_DIR/Contents/Frameworks/Sparkle.framework"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc signing ${APP_NAME}.app..."
  for dylib in "$APP_DIR/Contents/Frameworks/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/librime.1.dylib"; do
    codesign --force --sign - "$dylib"
  done
  codesign --force --sign - "$SPARKLE_FW/Versions/B/XPCServices/Installer.xpc"
  codesign --force --sign - "$SPARKLE_FW/Versions/B/XPCServices/Downloader.xpc"
  codesign --force --sign - "$SPARKLE_FW/Versions/B/Autoupdate"
  codesign --force --sign - "$SPARKLE_FW/Versions/B/Updater.app"
  codesign --force --sign - "$SPARKLE_FW"
  codesign --force --sign - "$PREFS_APP"
  codesign --force --sign - "$APP_DIR"
else
  echo "==> Signing ${APP_NAME}.app with Hardened Runtime ($SIGN_IDENTITY)..."
  ENTITLEMENTS="$ROOT/Resources/Chime.entitlements"
  for dylib in "$APP_DIR/Contents/Frameworks/rime-plugins/"*.dylib "$APP_DIR/Contents/Frameworks/librime.1.dylib"; do
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$dylib"
  done
  # Sparkle 2 requires inside-out Hardened Runtime signing of every nested XPC/helper executable
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$SPARKLE_FW/Versions/B/XPCServices/Installer.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$SPARKLE_FW/Versions/B/XPCServices/Downloader.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$SPARKLE_FW/Versions/B/Autoupdate"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$SPARKLE_FW/Versions/B/Updater.app"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$SPARKLE_FW"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$PREFS_APP"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$SIGN_IDENTITY" "$APP_DIR"
fi

codesign --verify --deep --strict "$APP_DIR"
echo "==> Built: $APP_DIR"
