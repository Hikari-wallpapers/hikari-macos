#!/bin/bash
set -euo pipefail

# Env-driven Developer ID signing + Apple notarization helper.
# Never hardcode credentials in this script.
# Required env vars:
#   CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="hikari-notary"   (created via `xcrun notarytool store-credentials`)

TARGET="${1:-Hikari.app}"

if [ -z "${CODESIGN_IDENTITY:-}" ]; then
    echo "ERROR: Set CODESIGN_IDENTITY env var (e.g. 'Developer ID Application: ...')."
    exit 1
fi

echo "Signing $TARGET with hardened runtime..."
codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$TARGET"
codesign --verify --deep --strict "$TARGET"

if [ -n "${NOTARY_PROFILE:-}" ]; then
    ZIP_PATH="/tmp/$(basename "$TARGET").zip"
    ditto -c -k --keepParent "$TARGET" "$ZIP_PATH"
    echo "Submitting $ZIP_PATH for notarization using profile '$NOTARY_PROFILE'..."
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$TARGET"
    rm -f "$ZIP_PATH"
    echo "Notarized and stapled: $TARGET"
else
    echo "NOTARY_PROFILE not set; skipping Apple notarization."
fi
