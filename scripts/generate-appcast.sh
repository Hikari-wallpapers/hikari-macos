#!/bin/bash
set -euo pipefail

# Signs a DMG with Sparkle's EdDSA key and updates appcast.xml if Sparkle tools are present.
# Pass SPARKLE_PRIVATE_KEY via environment or keep your key in macOS Keychain.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DMG_PATH="${1:-$ROOT_DIR/Hikari-1.2.0.dmg}"

if [ ! -f "$DMG_PATH" ]; then
    echo "ERROR: DMG not found at $DMG_PATH"
    exit 1
fi

GEN_APPCAST="$(find "$ROOT_DIR/.build" -name generate_appcast -type f 2>/dev/null | head -n 1 || true)"
SIGN_UPDATE="$(find "$ROOT_DIR/.build" -name sign_update -type f 2>/dev/null | head -n 1 || true)"

SIZE="$(stat -f%z "$DMG_PATH")"
echo "DMG: $DMG_PATH ($SIZE bytes)"

if [ -n "$SIGN_UPDATE" ]; then
    echo "Found Sparkle sign_update at $SIGN_UPDATE"
    if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
        echo "$SPARKLE_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$DMG_PATH"
    else
        "$SIGN_UPDATE" "$DMG_PATH"
    fi
elif [ -n "$GEN_APPCAST" ]; then
    echo "Running generate_appcast..."
    "$GEN_APPCAST" "$(dirname "$DMG_PATH")"
else
    echo "Sparkle CLI binaries not found in .build yet. Run 'swift build' first."
fi
