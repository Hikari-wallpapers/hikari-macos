#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/Hikari.app"
VERSION="${1:-1.5.0}"
DMG_PATH="$ROOT_DIR/Hikari-${VERSION}.dmg"
STAGING_DIR="$(mktemp -d)"

trap 'rm -rf "$STAGING_DIR"' EXIT

if [ ! -d "$APP_BUNDLE" ]; then
    HIKARI_VERSION="$VERSION" "$ROOT_DIR/scripts/build-app.sh"
fi

echo "Preparing DMG staging directory..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/Hikari.app"
ln -s /Applications "$STAGING_DIR/Applications"

# Generate branded Retina Aurora background inside hidden .background/ folder
mkdir -p "$STAGING_DIR/.background"
if [ -f "$ROOT_DIR/scripts/generate-dmg-bg.swift" ]; then
    swift "$ROOT_DIR/scripts/generate-dmg-bg.swift" "$STAGING_DIR/.background/dmg-bg.png" || true
fi

rm -f "$DMG_PATH"

if diskutil help image create from >/dev/null 2>&1; then
    echo "Creating $DMG_PATH using diskutil image create from..."
    diskutil image create from \
        --format UDZO \
        --volumeName "Hikari ${VERSION}" \
        "$STAGING_DIR" \
        "$DMG_PATH"
else
    echo "Creating $DMG_PATH using hdiutil create (fallback for older macOS runners)..."
    hdiutil create \
        -volname "Hikari ${VERSION}" \
        -srcfolder "$STAGING_DIR" \
        -ov \
        -format UDZO \
        "$DMG_PATH"
fi

echo "Done: $DMG_PATH"
