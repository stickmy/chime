#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SPARKLE_VERSION="2.11.2"
ARCHIVE="Sparkle-${SPARKLE_VERSION}.tar.xz"
URL="https://github.com/sparkle-project/Sparkle/releases/download/${SPARKLE_VERSION}/${ARCHIVE}"
VENDOR_DIR="${ROOT_DIR}/Vendor/Sparkle"

if [[ -d "${VENDOR_DIR}/Sparkle.framework/Versions/Current" && -x "${VENDOR_DIR}/bin/sign_update" ]]; then
    echo "Sparkle ${SPARKLE_VERSION} already present at ${VENDOR_DIR}"
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "Downloading Sparkle ${SPARKLE_VERSION} (macOS universal)..."
curl -fL "${URL}" -o "${TMP_DIR}/${ARCHIVE}"

echo "Extracting..."
tar -xJf "${TMP_DIR}/${ARCHIVE}" -C "${TMP_DIR}"

rm -rf "${VENDOR_DIR}"
mkdir -p "${VENDOR_DIR}"
cp -a "${TMP_DIR}/Sparkle.framework" "${VENDOR_DIR}/Sparkle.framework"
if [[ -d "${TMP_DIR}/bin" ]]; then
    cp -a "${TMP_DIR}/bin" "${VENDOR_DIR}/bin"
fi

echo "Installed Sparkle ${SPARKLE_VERSION} into ${VENDOR_DIR}"
ls -la "${VENDOR_DIR}" "${VENDOR_DIR}/bin"
