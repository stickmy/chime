#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="0.1.0"
BUILD_NUMBER="1"
UNIVERSAL=true
SIGN_IDENTITY="-"
INSTALLER_IDENTITY=""
NOTARIZE=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --build-number) BUILD_NUMBER="$2"; shift 2 ;;
    --no-universal) UNIVERSAL=false; shift ;;
    --universal) UNIVERSAL=true; shift ;;
    --sign-identity) SIGN_IDENTITY="$2"; shift 2 ;;
    --installer-identity) INSTALLER_IDENTITY="$2"; shift 2 ;;
    --notarize) NOTARIZE=true; shift ;;
    *)
      echo "Usage: $0 [--version <semver>] [--build-number <n>] [--universal|--no-universal] [--sign-identity <AppID>] [--installer-identity <InstallerID>] [--notarize]" >&2
      exit 1
      ;;
  esac
done

BUILD_ARGS=(
  --release
  --app-name Chime
  --version "$VERSION"
  --build-number "$BUILD_NUMBER"
  --sign-identity "$SIGN_IDENTITY"
)
if [[ "$UNIVERSAL" == true ]]; then
  BUILD_ARGS+=(--universal)
fi

"$ROOT/scripts/build-app.sh" "${BUILD_ARGS[@]}"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

APP_SRC="$ROOT/dist/Chime.app"
PKG_ROOT="$WORK_DIR/pkgroot"
PKG_SCRIPTS="$WORK_DIR/scripts"
COMPONENT_PKG="$WORK_DIR/Chime-component.pkg"
DIST_XML="$WORK_DIR/distribution.xml"
FINAL_PKG="$ROOT/dist/Chime-${VERSION}.pkg"
DMG_STAGING="$WORK_DIR/dmg-staging"
FINAL_DMG="$ROOT/dist/Chime-${VERSION}.dmg"

mkdir -p "$PKG_ROOT/Library/Input Methods" "$PKG_SCRIPTS" "$DMG_STAGING"
cp -R "$APP_SRC" "$PKG_ROOT/Library/Input Methods/Chime.app"
cp "$ROOT/packaging/scripts/preinstall" "$PKG_SCRIPTS/preinstall"
cp "$ROOT/packaging/scripts/postinstall" "$PKG_SCRIPTS/postinstall"
chmod +x "$PKG_SCRIPTS/preinstall" "$PKG_SCRIPTS/postinstall"

echo "==> Building component package (non-relocatable -> /Library/Input Methods/Chime.app)..."
COMPONENT_PLIST="$WORK_DIR/components.plist"
pkgbuild --analyze --root "$PKG_ROOT" "$COMPONENT_PLIST"
python3 - "$COMPONENT_PLIST" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, "rb") as f:
    items = plistlib.load(f)
for entry in items:
    entry["BundleIsRelocatable"] = False
with open(path, "wb") as f:
    plistlib.dump(items, f)
PY

pkgbuild \
  --root "$PKG_ROOT" \
  --component-plist "$COMPONENT_PLIST" \
  --scripts "$PKG_SCRIPTS" \
  --identifier "com.shiki.inputmethod.RimeLiquid.pkg" \
  --version "$VERSION" \
  --install-location "/" \
  "$COMPONENT_PKG"

sed "s/__VERSION__/${VERSION}/g" "$ROOT/packaging/distribution.xml" > "$DIST_XML"

PRODUCT_ARGS=(
  --distribution "$DIST_XML"
  --package-path "$WORK_DIR"
  --resources "$ROOT/packaging/resources"
)
if [[ -n "$INSTALLER_IDENTITY" ]]; then
  echo "==> Signing installer package with: $INSTALLER_IDENTITY"
  PRODUCT_ARGS+=(--sign "$INSTALLER_IDENTITY" --timestamp)
fi

rm -f "$FINAL_PKG"
productbuild "${PRODUCT_ARGS[@]}" "$FINAL_PKG"

if [[ -n "$INSTALLER_IDENTITY" ]]; then
  pkgutil --check-signature "$FINAL_PKG"
fi

echo "==> Creating DMG: $FINAL_DMG"
cp "$FINAL_PKG" "$DMG_STAGING/Chime.pkg"
rm -f "$FINAL_DMG"
hdiutil create \
  -volname "Chime ${VERSION}" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$FINAL_DMG"

if [[ "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Signing DMG with: $SIGN_IDENTITY"
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$FINAL_DMG"
  codesign --verify --verbose=2 "$FINAL_DMG"
fi

if [[ "$NOTARIZE" == true ]]; then
  echo "==> Submitting DMG for Apple Notarization..."
  if [[ -n "${APPLE_NOTARY_KEY_PATH:-}" && -n "${APPLE_NOTARY_KEY_ID:-}" && -n "${APPLE_NOTARY_ISSUER_ID:-}" ]]; then
    xcrun notarytool submit "$FINAL_DMG" \
      --key "$APPLE_NOTARY_KEY_PATH" \
      --key-id "$APPLE_NOTARY_KEY_ID" \
      --issuer "$APPLE_NOTARY_ISSUER_ID" \
      --wait
  elif [[ -n "${APPLE_NOTARY_APPLE_ID:-}" && -n "${APPLE_NOTARY_PASSWORD:-}" && -n "${APPLE_TEAM_ID:-}" ]]; then
    xcrun notarytool submit "$FINAL_DMG" \
      --apple-id "$APPLE_NOTARY_APPLE_ID" \
      --password "$APPLE_NOTARY_PASSWORD" \
      --team-id "$APPLE_TEAM_ID" \
      --wait
  else
    echo "Error: --notarize requires either (APPLE_NOTARY_KEY_PATH, APPLE_NOTARY_KEY_ID, APPLE_NOTARY_ISSUER_ID) or (APPLE_NOTARY_APPLE_ID, APPLE_NOTARY_PASSWORD, APPLE_TEAM_ID)" >&2
    exit 1
  fi

  echo "==> Stapling notarization ticket to DMG..."
  xcrun stapler staple "$FINAL_DMG"
  xcrun stapler validate "$FINAL_DMG"
  spctl -a -t open --context context:primary-signature -v "$FINAL_DMG"
fi

(cd "$ROOT/dist" && shasum -a 256 "$(basename "$FINAL_DMG")" > "${FINAL_DMG}.sha256")
echo "==> Packaged DMG: $FINAL_DMG ($(du -sh "$FINAL_DMG" | awk '{print $1}'))"
cat "${FINAL_DMG}.sha256"
