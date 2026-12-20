#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Cyberpunk Editor For Mac"
VERSION="${VERSION:-1.0.0}"
APP_DIR="$ROOT_DIR/dist/$APP_NAME.app"
DMG_NAME="Cyberpunk-Editor-For-Mac-$VERSION.dmg"
DMG_PATH="$ROOT_DIR/dist/$DMG_NAME"
STAGING_DIR="$(mktemp -d)"

cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

if [ ! -d "$APP_DIR" ]; then
    echo "App bundle not found, running scripts/build_app.sh first..."
    "$ROOT_DIR/scripts/build_app.sh"
fi

echo "Preparing DMG staging directory..."
cp -R "$APP_DIR" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"
echo "Creating $DMG_PATH..."
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "Built $DMG_PATH successfully."
ls -lh "$DMG_PATH"
