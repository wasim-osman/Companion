#!/usr/bin/env bash
# Builds Companion and packages it as a self-contained .app bundle.
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Companion"
APP_DIR="$SCRIPT_DIR/$APP_NAME.app"
BUNDLE_EXECUTABLE="Companion"
BUNDLE_ID="com.wasim.companion"

if [ -z "$DEVELOPER_DIR" ] && compgen -G "/Applications/Xcode*.app" >/dev/null; then
  export DEVELOPER_DIR="$(ls -d /Applications/Xcode*.app 2>/dev/null | head -n1)/Contents/Developer"
fi

cd "$SCRIPT_DIR"

echo ""
echo "═══════════════════════════════════════════════"
echo "  Building Companion (native Swift, no deps)"
echo "═══════════════════════════════════════════════"
echo ""

echo "▸ Compiling (release, arm64)…"
swift build -c release --arch arm64

BINARY="$SCRIPT_DIR/.build/arm64-apple-macosx/release/$BUNDLE_EXECUTABLE"
if [ ! -f "$BINARY" ]; then
    echo "Error: Build succeeded but binary not found at $BINARY"
    exit 1
fi

echo "▸ Assembling .app bundle…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
cp "$BINARY" "$APP_DIR/Contents/MacOS/$BUNDLE_EXECUTABLE"
if [ -f "$SCRIPT_DIR/AppIcon.icns" ]; then
  cp "$SCRIPT_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>    <string>$BUNDLE_EXECUTABLE</string>
    <key>CFBundleIdentifier</key>    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>          <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>   <string>$APP_NAME</string>
    <key>CFBundleVersion</key>       <string>1.0</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundlePackageType</key>   <string>APPL</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleIconFile</key>      <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSMicrophoneUsageDescription</key><string>Companion records your microphone to transcribe meetings on-device.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Companion uses on-device speech recognition to transcribe your meetings.</string>
    <key>NSPrincipalClass</key>      <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>NSSupportsSuddenTermination</key><false/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Wasim Osman</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict>
</plist>
PLIST

# Prefer a stable self-signed identity so macOS TCC permissions (Accessibility,
# Screen Recording, Microphone) survive rebuilds. Uses a dedicated keychain
# (known password) so codesign never shows an unlock prompt. Falls back to ad-hoc.
SIGN_ID="Companion Signing"
KC_NAME="companion-signing.keychain"
KC_PASS="companion"
bash "$SCRIPT_DIR/Tools/setup_signing.sh" || true
security unlock-keychain -p "$KC_PASS" "$KC_NAME" 2>/dev/null || true
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_ID"; then
    echo "▸ Signing with stable identity ($SIGN_ID)…"
    codesign --force --deep --sign "$SIGN_ID" --keychain "$KC_NAME" "$APP_DIR"
else
    echo "▸ Signing (ad-hoc)…"
    codesign --force --deep --sign - "$APP_DIR"
fi

echo ""
echo "✅  Done: $APP_DIR"
echo ""
echo "   • Double-click to launch, or drag to /Applications"
echo "   • First recording: grant Microphone + Screen Recording when prompted"
echo "   • Transcription (SpeechAnalyzer) and summaries (Apple Intelligence) are on-device"
echo ""
