#!/bin/bash
set -euo pipefail

# Signs a DMG with Sparkle's EdDSA key and automatically updates appcast.xml.
# Usage: ./scripts/generate-appcast.sh <dmg-path> [version] [build-number]

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${2:-1.3.0}"
BUILD_NUMBER="${3:-4}"
DMG_PATH="${1:-$ROOT_DIR/Hikari-${VERSION}.dmg}"
APPCAST_PATH="$ROOT_DIR/appcast.xml"

if [ ! -f "$DMG_PATH" ]; then
    echo "ERROR: DMG not found at $DMG_PATH"
    exit 1
fi

SIZE="$(stat -f%z "$DMG_PATH")"
SIGN_UPDATE="$(find "$ROOT_DIR/.build" -name sign_update -type f 2>/dev/null | head -n 1 || true)"

SIG=""
if [ -n "$SIGN_UPDATE" ]; then
    echo "Signing $DMG_PATH with $SIGN_UPDATE..."
    if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
        OUT="$(echo "$SPARKLE_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$DMG_PATH")"
    else
        OUT="$("$SIGN_UPDATE" "$DMG_PATH")"
    fi
    echo "$OUT"
    SIG="$(echo "$OUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
fi

if [ -n "$SIG" ] && [ -f "$APPCAST_PATH" ]; then
    python3 - "$APPCAST_PATH" "$VERSION" "$BUILD_NUMBER" "$SIZE" "$SIG" << 'PYEOF'
import re, sys
path, version, build, size, sig = sys.argv[1:6]
text = open(path, encoding="utf-8").read()
text = re.sub(r"<title>Version [^<]+</title>", f"<title>Version {version}</title>", text, count=1)
text = re.sub(r"<sparkle:version>[^<]+</sparkle:version>", f"<sparkle:version>{build}</sparkle:version>", text, count=1)
text = re.sub(r"<sparkle:shortVersionString>[^<]+</sparkle:shortVersionString>", f"<sparkle:shortVersionString>{version}</sparkle:shortVersionString>", text, count=1)
url = f"https://github.com/Hikari-wallpapers/hikari-macos/releases/download/v{version}/Hikari-{version}.dmg"
text = re.sub(
    r'<enclosure url="[^"]+" type="application/octet-stream" sparkle:edSignature="[^"]*" length="[^"]*" />',
    f'<enclosure url="{url}" type="application/octet-stream" sparkle:edSignature="{sig}" length="{size}" />',
    text,
    count=1
)
open(path, "w", encoding="utf-8").write(text)
print(f"Updated {path} for v{version} (build {build}, {size} bytes)")
PYEOF
else
    echo "WARN: Signature or appcast.xml missing; left appcast.xml unchanged."
fi
