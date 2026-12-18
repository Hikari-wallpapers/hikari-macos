#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/Hikari.app"
VERSION="${1:-1.2.0}"
DMG_PATH="$ROOT_DIR/Hikari-${VERSION}.dmg"
STAGING_DIR="$(mktemp -d)"

trap 'rm -rf "$STAGING_DIR"' EXIT

if [ ! -d "$APP_BUNDLE" ]; then
    HIKARI_VERSION="$VERSION" "$ROOT_DIR/scripts/build-app.sh"
fi

echo "Preparing DMG staging directory..."
cp -R "$APP_BUNDLE" "$STAGING_DIR/Hikari.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"
echo "Creating $DMG_PATH using diskutil image create from..."
diskutil image create from \
    --format UDZO \
    --volumeName "Hikari ${VERSION}" \
    "$STAGING_DIR" \
    "$DMG_PATH"

echo "Done: $DMG_PATH"
