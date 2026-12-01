#!/bin/bash
# Build Subliminal.app from the Swift package.
# The app goes into the "build" folder.
set -euo pipefail

cd "$(dirname "$0")"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/Subliminal.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Subliminal" "$APP/Contents/MacOS/Subliminal"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Subliminal</string>
    <key>CFBundleIdentifier</key>
    <string>local.subliminal</string>
    <key>CFBundleName</key>
    <string>Subliminal</string>
    <key>CFBundleDisplayName</key>
    <string>Subliminal</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Sign the app with an ad-hoc signature. macOS needs a signature to run the app on Apple silicon.
codesign --force --sign - "$APP"

echo "Built $APP"
