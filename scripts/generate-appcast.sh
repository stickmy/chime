#!/usr/bin/env bash
set -euo pipefail

# Generate (or prepend to) a Sparkle 2 appcast.xml for a signed Chime .pkg release.
#
# Usage:
#   SPARKLE_PRIVATE_KEY="<base64>" ./scripts/generate-appcast.sh \
#     --version 0.2.0 \
#     --pkg dist/Chime-0.2.0.pkg \
#     --download-url https://github.com/stickmy/chime/releases/download/v0.2.0/Chime-0.2.0.pkg \
#     --release-notes-url https://github.com/stickmy/chime/releases/tag/v0.2.0 \
#     [--previous-appcast https://github.com/stickmy/chime/releases/latest/download/appcast.xml] \
#     [--output dist/appcast.xml]

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION=""
BUILD_VERSION=""
PKG_PATH=""
DOWNLOAD_URL=""
RELEASE_NOTES_URL=""
MIN_OS="26.0"
PREVIOUS_APPCAST=""
OUTPUT_PATH="$ROOT/dist/appcast.xml"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --build-version) BUILD_VERSION="$2"; shift 2 ;;
    --pkg) PKG_PATH="$2"; shift 2 ;;
    --download-url) DOWNLOAD_URL="$2"; shift 2 ;;
    --release-notes-url) RELEASE_NOTES_URL="$2"; shift 2 ;;
    --min-os) MIN_OS="$2"; shift 2 ;;
    --previous-appcast) PREVIOUS_APPCAST="$2"; shift 2 ;;
    --output) OUTPUT_PATH="$2"; shift 2 ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$VERSION" || -z "$PKG_PATH" || -z "$DOWNLOAD_URL" ]]; then
  echo "Usage: $0 --version <semver> --pkg <path> --download-url <url> [--release-notes-url <url>] [--previous-appcast <url-or-file>] [--output <path>]" >&2
  exit 1
fi

if [[ ! -f "$PKG_PATH" ]]; then
  echo "Error: package not found at $PKG_PATH" >&2
  exit 1
fi

if [[ ! -x "$ROOT/Vendor/Sparkle/bin/sign_update" ]]; then
  "$ROOT/scripts/fetch-sparkle.sh"
fi

if [[ -z "${SPARKLE_PRIVATE_KEY:-}" ]]; then
  echo "Error: SPARKLE_PRIVATE_KEY environment variable is required to sign the update enclosure." >&2
  exit 1
fi

EFFECTIVE_BUILD="${BUILD_VERSION:-$VERSION}"
RELEASE_NOTES_URL="${RELEASE_NOTES_URL:-https://github.com/stickmy/chime/releases/tag/v${VERSION}}"
FILE_LENGTH="$(stat -f%z "$PKG_PATH")"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

ED_SIGNATURE="$(printf '%s\n' "$SPARKLE_PRIVATE_KEY" | "$ROOT/Vendor/Sparkle/bin/sign_update" --ed-key-file - -p "$PKG_PATH")"
if [[ -z "$ED_SIGNATURE" ]]; then
  echo "Error: Sparkle sign_update returned empty signature." >&2
  exit 1
fi

TMP_PREV=""
cleanup() {
  if [[ -n "$TMP_PREV" && -f "$TMP_PREV" ]]; then
    rm -f "$TMP_PREV"
  fi
}
trap cleanup EXIT

if [[ -n "$PREVIOUS_APPCAST" ]]; then
  if [[ "$PREVIOUS_APPCAST" == http://* || "$PREVIOUS_APPCAST" == https://* ]]; then
    TMP_PREV="$(mktemp)"
    if ! curl -fsSL "$PREVIOUS_APPCAST" -o "$TMP_PREV" 2>/dev/null; then
      rm -f "$TMP_PREV"
      TMP_PREV=""
    fi
  elif [[ -f "$PREVIOUS_APPCAST" ]]; then
    TMP_PREV="$PREVIOUS_APPCAST"
  fi
fi

mkdir -p "$(dirname "$OUTPUT_PATH")"

python3 - "$OUTPUT_PATH" "$VERSION" "$EFFECTIVE_BUILD" "$MIN_OS" "$PUB_DATE" "$DOWNLOAD_URL" "$FILE_LENGTH" "$ED_SIGNATURE" "$RELEASE_NOTES_URL" "${TMP_PREV}" <<'PY'
import sys
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

(
    output_path,
    version,
    build_version,
    min_os,
    pub_date,
    download_url,
    file_length,
    ed_signature,
    release_notes_url,
    prev_path,
) = sys.argv[1:11]

SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE_NS)

existing_items_xml = []
if prev_path:
    try:
        tree = ET.parse(prev_path)
        channel = tree.getroot().find("channel")
        if channel is not None:
            for item in channel.findall("item"):
                enc = item.find("enclosure")
                item_ver = None
                ver_el = item.find(f"{{{SPARKLE_NS}}}version")
                if ver_el is not None and ver_el.text:
                    item_ver = ver_el.text.strip()
                elif enc is not None:
                    item_ver = enc.attrib.get(f"{{{SPARKLE_NS}}}version")
                if item_ver == build_version:
                    continue
                # Normalize indentation cleanly
                ET.indent(item, space="  ", level=2)
                xml_str = ET.tostring(item, encoding="unicode")
                # Strip duplicate xmlns:sparkle declarations on child items
                xml_str = xml_str.replace(f' xmlns:sparkle="{SPARKLE_NS}"', "")
                existing_items_xml.append("    " + xml_str.strip())
    except Exception as exc:
        print(f"Warning: ignoring unreadable previous appcast ({exc})", file=sys.stderr)

# Keep latest 10 historical releases to prevent unbounded growth
existing_items_xml = existing_items_xml[:9]

new_item = f"""    <item>
      <title>Chime {escape(version)} (清韵)</title>
      <sparkle:version>{escape(build_version)}</sparkle:version>
      <sparkle:shortVersionString>{escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{escape(min_os)}</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>{escape(release_notes_url)}</sparkle:releaseNotesLink>
      <pubDate>{escape(pub_date)}</pubDate>
      <enclosure url="{escape(download_url)}"
                 sparkle:version="{escape(build_version)}"
                 sparkle:shortVersionString="{escape(version)}"
                 sparkle:edSignature="{escape(ed_signature)}"
                 length="{escape(file_length)}"
                 type="application/octet-stream" />
    </item>"""

all_items = "\n".join([new_item] + existing_items_xml)

feed = f"""<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="{SPARKLE_NS}">
  <channel>
    <title>Chime (清韵) 更新频道</title>
    <link>https://github.com/stickmy/chime/releases</link>
    <description>Chime (清韵) macOS 输入法官方更新频道</description>
    <language>zh-Hans</language>
{all_items}
  </channel>
</rss>
"""

# Strict XML validation before writing
ET.fromstring(feed)

with open(output_path, "w", encoding="utf-8") as f:
    f.write(feed)

print(f"Generated Sparkle appcast: {output_path} (version={version}, length={file_length})")
PY
