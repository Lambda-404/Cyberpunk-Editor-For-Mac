#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building Cyberpunk Editor For Mac (release)..."
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/CyberpunkEditorForMac"
APP_NAME="Cyberpunk Editor For Mac"
APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/CyberpunkEditorForMac"
chmod +x "$MACOS_DIR/CyberpunkEditorForMac"

# Copy SwiftPM resource bundle, direct JSON fallback, and app icon
if [ -d "$BIN_DIR/CyberpunkEditorForMac_CyberSaveCore.bundle" ]; then
    cp -R "$BIN_DIR/CyberpunkEditorForMac_CyberSaveCore.bundle" "$RESOURCES_DIR/"
fi
if [ -f "$ROOT_DIR/Sources/CyberSaveCore/Resources/ItemDatabase25.json" ]; then
    cp "$ROOT_DIR/Sources/CyberSaveCore/Resources/ItemDatabase25.json" "$RESOURCES_DIR/ItemDatabase25.json"
fi
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>CyberpunkEditorForMac</string>
    <key>CFBundleIdentifier</key>
    <string>com.cyberpunkeditor.mac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Cyberpunk Editor For Mac</string>
    <key>CFBundleDisplayName</key>
    <string>Cyberpunk Editor For Mac</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --verbose=2 "$APP_DIR"

echo "Built $APP_DIR successfully."
