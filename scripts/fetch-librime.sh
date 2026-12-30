#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RIME_VERSION="1.19.0"
ARCHIVE="rime-${RIME_VERSION}-macOS-universal.tar.bz2"
URL="https://github.com/rime/librime/releases/download/${RIME_VERSION}/${ARCHIVE}"
VENDOR_DIR="${ROOT_DIR}/Vendor/librime"

if [[ -f "${VENDOR_DIR}/include/rime_api.h" && -f "${VENDOR_DIR}/lib/librime.1.dylib" ]]; then
    echo "librime ${RIME_VERSION} already present at ${VENDOR_DIR}"
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "Downloading librime ${RIME_VERSION} (macOS universal)..."
curl -fL "${URL}" -o "${TMP_DIR}/${ARCHIVE}"

echo "Extracting..."
tar -xjf "${TMP_DIR}/${ARCHIVE}" -C "${TMP_DIR}"

rm -rf "${VENDOR_DIR}"
mkdir -p "${VENDOR_DIR}"
cp -R "${TMP_DIR}/dist/"* "${VENDOR_DIR}/"

# Ensure canonical librime.dylib symlink exists for swiftc -lrime
if [[ ! -e "${VENDOR_DIR}/lib/librime.dylib" && -e "${VENDOR_DIR}/lib/librime.1.dylib" ]]; then
    ln -sf librime.1.dylib "${VENDOR_DIR}/lib/librime.dylib"
fi

echo "Installed librime ${RIME_VERSION} into ${VENDOR_DIR}"
ls -la "${VENDOR_DIR}/lib" "${VENDOR_DIR}/include"
