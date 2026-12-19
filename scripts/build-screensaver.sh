#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SAVER_NAME="HikariScreenSaver"
BUNDLE="$ROOT_DIR/${SAVER_NAME}.saver"
SRC="$ROOT_DIR/HikariScreenSaver/HikariScreenSaverView.swift"

echo "Building ${SAVER_NAME}.saver..."
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

swiftc \
    -emit-library \
    -O \
    -target arm64-apple-macos14.0 \
    -framework AppKit \
    -framework Metal \
    -framework MetalKit \
    -framework ScreenSaver \
    -Xlinker -install_name -Xlinker "@rpath/${SAVER_NAME}" \
    -o "$BUNDLE/Contents/MacOS/$SAVER_NAME" \
    "$SRC"

cat > "$BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>HikariScreenSaver</string>
    <key>CFBundleIdentifier</key>
    <string>local.osman.hikari.screensaver</string>
    <key>CFBundleName</key>
    <string>HikariScreenSaver</string>
    <key>CFBundlePackageType</key>
    <string>BNDL</string>
    <key>CFBundleShortVersionString</key>
    <string>3.5.0</string>
    <key>CFBundleVersion</key>
    <string>9</string>
    <key>NSPrincipalClass</key>
    <string>HikariScreenSaverView</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$BUNDLE"
ditto -c -k --keepParent "$BUNDLE" "$ROOT_DIR/${SAVER_NAME}.saver.zip"
echo "Done: $BUNDLE"
