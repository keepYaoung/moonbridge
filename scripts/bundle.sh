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

# Ad-hoc sign. NOTE: an ad-hoc signature has no stable identity, so macOS
# re-prompts for TCC permissions (screen recording, accessibility) after
# each rebuild. For a signature that survives rebuilds, pass a Developer
# ID: ECLIPSE_SIGN_ID="Developer ID Application: ..." scripts/bundle.sh
SIGN_ID="${ECLIPSE_SIGN_ID:--}"
echo "▸ codesign (identity: $SIGN_ID)"
codesign --force --sign "$SIGN_ID" "$APP"

echo "✓ built $APP"
echo "  install:  cp -r \"$APP\" /Applications/"
echo "  run:      open \"$APP\""
