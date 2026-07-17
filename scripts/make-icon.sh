#!/bin/sh
# Regenerate Resources/moonbridge.icns from Resources/moonbridge.svg.
# Needs librsvg (brew install librsvg) and Xcode's iconutil.
# Usage: scripts/make-icon.sh   (run from repo root)
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Resources/moonbridge.svg"
ICONSET="$ROOT/.build/moonbridge.iconset"

command -v rsvg-convert >/dev/null 2>&1 || {
    echo "rsvg-convert가 필요합니다: brew install librsvg" >&2
    exit 1
}

rm -rf "$ICONSET"
mkdir -p "$ICONSET"

render() { rsvg-convert -w "$1" -h "$1" "$SVG" -o "$ICONSET/$2"; }

render 16   icon_16x16.png
render 32   icon_16x16@2x.png
render 32   icon_32x32.png
render 64   icon_32x32@2x.png
render 128  icon_128x128.png
render 256  icon_128x128@2x.png
render 256  icon_256x256.png
render 512  icon_256x256@2x.png
render 512  icon_512x512.png
render 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET" -o "$ROOT/Resources/moonbridge.icns"
rm -rf "$ICONSET"
echo "✓ Resources/moonbridge.icns"
