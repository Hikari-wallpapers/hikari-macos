#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Hikari"
VERSION="${HIKARI_VERSION:-1.5.0}"
BUILD_NUMBER="${HIKARI_BUILD_NUMBER:-6}"
FEED_URL="${SPARKLE_FEED_URL:-https://raw.githubusercontent.com/Hikari-wallpapers/hikari-macos/main/appcast.xml}"
PUBLIC_ED_KEY="${SPARKLE_PUBLIC_KEY:-r/Ea0N7nRTfkW8rXOjMT+VVLMPt+90oinJGn5L1BF3Y=}"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"

echo "Building $APP_NAME v$VERSION (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
EXECUTABLE="$BIN_DIR/$APP_NAME"

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks"

cp "$EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Sources/HikariCore/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# Copy only HikariCore's resource bundle (avoids stale duplicate Hikari_Hikari.bundle)
if [ -d "$BIN_DIR/Hikari_HikariCore.bundle" ]; then
    cp -R "$BIN_DIR/Hikari_HikariCore.bundle" "$APP_BUNDLE/Contents/Resources/"
fi

# Embed Sparkle.framework when present in build output
if [ -d "$BIN_DIR/Sparkle.framework" ]; then
    cp -R "$BIN_DIR/Sparkle.framework" "$APP_BUNDLE/Contents/Frameworks/"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_BUNDLE/Contents/MacOS/$APP_NAME" 2>/dev/null || true
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Hikari</string>
    <key>CFBundleIdentifier</key>
    <string>local.osman.hikari</string>
    <key>CFBundleName</key>
    <string>Hikari</string>
    <key>CFBundleDisplayName</key>
    <string>Hikari</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Используется только при включённом аудио-визуализаторе обоев (если выбран микрофон).</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Используется только для аудио-визуализатора системного звука через ScreenCaptureKit.</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>local.osman.hikari.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>hikari</string>
            </array>
        </dict>
    </array>
    <key>SUFeedURL</key>
    <string>${FEED_URL}</string>
    <key>SUPublicEDKey</key>
    <string>${PUBLIC_ED_KEY}</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
</dict>
</plist>
EOF

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Done: $APP_BUNDLE"
