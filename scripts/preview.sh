#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ ! -f "$ROOT/Vendor/librime/lib/librime.1.dylib" ]]; then
  "$ROOT/scripts/fetch-librime.sh"
fi

cd "$ROOT"
swift build --product ChimePreferences
BIN_DIR="$(swift build --show-bin-path)"
exec "$BIN_DIR/ChimePreferences"
