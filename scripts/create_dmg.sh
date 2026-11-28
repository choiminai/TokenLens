#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TokenLens"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "Error: $APP_BUNDLE not found. Run scripts/build_app.sh first." >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")"
DMG_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}.dmg"
STAGING_DIR="$(mktemp -d /tmp/tokenlens-dmg.XXXXXX)"

trap 'rm -rf "$STAGING_DIR"' EXIT

echo "Preparing DMG staging directory for $APP_NAME $VERSION..."
ditto "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"
echo "Creating $DMG_PATH..."
hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "Verifying $DMG_PATH..."
hdiutil verify "$DMG_PATH"
echo "Done: $DMG_PATH"
