#!/bin/sh
# Assemble eclipse.app from the SwiftPM release binary.
# Usage: scripts/bundle.sh   (run from repo root)
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/.build/eclipse.app"
CONTENTS="$APP/Contents"

echo "▸ swift build -c release"
swift build -c release --package-path "$ROOT"

echo "▸ assembling $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/.build/release/eclipse" "$CONTENTS/MacOS/eclipse"

# App icon if present (Resources/eclipse.icns).
[ -f "$ROOT/Resources/eclipse.icns" ] && cp "$ROOT/Resources/eclipse.icns" "$CONTENTS/Resources/"

# Ad-hoc sign so macOS keeps a stable identity for TCC (screen recording,
# accessibility) permissions across rebuilds. Real distribution needs a
# Developer ID signature + notarization; this is enough for local use.
echo "▸ ad-hoc codesign"
codesign --force --deep --sign - "$APP"

echo "✓ built $APP"
echo "  install:  cp -r \"$APP\" /Applications/"
echo "  run:      open \"$APP\""
