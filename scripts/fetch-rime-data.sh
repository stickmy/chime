#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RIME_ICE_REF="${RIME_ICE_REF:-main}"
VENDOR_DIR="${ROOT_DIR}/Vendor/rime-ice"

if [[ -f "${VENDOR_DIR}/default.yaml" && -f "${VENDOR_DIR}/rime_ice.schema.yaml" && -d "${VENDOR_DIR}/cn_dicts" ]]; then
    echo "rime-ice data already present at ${VENDOR_DIR}"
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

URL="https://github.com/iDvel/rime-ice/archive/${RIME_ICE_REF}.tar.gz"
echo "Downloading rime-ice (${RIME_ICE_REF}) for zero-dependency bundled Rime dictionaries..."
curl -fL "${URL}" -o "${TMP_DIR}/rime-ice.tar.gz"

echo "Extracting rime-ice..."
tar -xzf "${TMP_DIR}/rime-ice.tar.gz" -C "${TMP_DIR}"

SRC_DIR="$(find "${TMP_DIR}" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
if [[ -z "${SRC_DIR}" || ! -f "${SRC_DIR}/default.yaml" ]]; then
    echo "Error: extracted rime-ice archive is missing default.yaml" >&2
    exit 1
fi

rm -rf "${VENDOR_DIR}"
mkdir -p "${VENDOR_DIR}"

# Copy only runtime Rime data (schemas, dictionaries, OpenCC tables, Lua helpers)
for item in \
    *.yaml \
    *.txt \
    *.lua \
    cn_dicts \
    en_dicts \
    opencc \
    lua
do
    for match in "${SRC_DIR}"/${item}; do
        if [[ -e "${match}" ]]; then
            cp -R "${match}" "${VENDOR_DIR}/"
        fi
    done
done

echo "Installed rime-ice runtime data into ${VENDOR_DIR} ($(du -sh "${VENDOR_DIR}" | awk '{print $1}'))"
