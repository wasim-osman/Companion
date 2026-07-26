#!/usr/bin/env bash
# Builds Companion and packages it into a distributable .dmg with a README
# and an Applications drop-target.
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Companion"
VERSION="0.1"
APP_DIR="$SCRIPT_DIR/$APP_NAME.app"
DMG_PATH="$SCRIPT_DIR/${APP_NAME}-${VERSION}.dmg"
VOL_NAME="$APP_NAME $VERSION"

cd "$SCRIPT_DIR"

echo "▸ Building the app…"
bash "$SCRIPT_DIR/build_app.sh"

if [ ! -d "$APP_DIR" ]; then
    echo "Error: $APP_DIR not found after build."; exit 1
fi

echo "▸ Staging .dmg contents…"
STAGE="$(mktemp -d)"
cp -R "$APP_DIR" "$STAGE/"
cp "$SCRIPT_DIR/dist-readme.txt" "$STAGE/READ ME.txt"
ln -s /Applications "$STAGE/Applications"

echo "▸ Creating $DMG_PATH…"
rm -f "$DMG_PATH"
hdiutil create -volname "$VOL_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null

rm -rf "$STAGE"

echo ""
echo "✅  Done: $DMG_PATH"
echo "   Size: $(du -h "$DMG_PATH" | cut -f1)"
echo "   Share this .dmg — users drag Companion to Applications and read READ ME.txt."
