#!/usr/bin/env bash
set -euo pipefail

# One-time setup helper to generate (or inspect) Chime's Sparkle 2 EdDSA signing keypair
# in your macOS Keychain, print SUPublicEDKey, and copy the private key directly to clipboard
# for pasting into GitHub Actions Secret SPARKLE_PRIVATE_KEY (never printing the private key).

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ACCOUNT="chime"

if [[ ! -x "$ROOT/Vendor/Sparkle/bin/generate_keys" ]]; then
  "$ROOT/scripts/fetch-sparkle.sh"
fi

echo "==> Generating/checking Sparkle EdDSA keypair in macOS Keychain (account: $ACCOUNT)..."
"$ROOT/Vendor/Sparkle/bin/generate_keys" --account "$ACCOUNT"

PUB_KEY="$("$ROOT/Vendor/Sparkle/bin/generate_keys" --account "$ACCOUNT" -p)"
TMP_DIR="$(mktemp -d)"
chmod 700 "$TMP_DIR"
TMP_KEY="$TMP_DIR/sparkle.key"
trap 'rm -rf "$TMP_DIR"' EXIT
"$ROOT/Vendor/Sparkle/bin/generate_keys" --account "$ACCOUNT" -x "$TMP_KEY"
tr -d '\n' < "$TMP_KEY" | pbcopy
rm -rf "$TMP_DIR"

echo ""
echo "==> Done!"
echo "1. SUPublicEDKey (safe to commit into Resources/Info.plist):"
echo "   $PUB_KEY"
echo ""
echo "2. Private key has been copied to your clipboard (NOT printed here)."
echo "   Paste it directly into GitHub -> Settings -> Secrets -> SPARKLE_PRIVATE_KEY"
