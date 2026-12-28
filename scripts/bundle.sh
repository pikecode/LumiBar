#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(tr -d '[:space:]' < VERSION)"
APP_NAME="LumiBar"
BUNDLE_ID="com.pikecode.LumiBar"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-universal.dmg"

mkdir -p "$DIST_DIR"

echo "==> Building $APP_NAME v$VERSION (Universal arm64 + x86_64)..."
swift build -c release --arch arm64 --arch x86_64

BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

echo "==> Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$DIST_DIR/AppIcon.icns"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$DIST_DIR/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -f "$DIST_DIR/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>LumiBar only captures menu bar icon thumbnails on demand when opening the floating bar. No screen recording or network upload occurs.</string>
</dict>
</plist>
EOF

echo "==> Signing $APP_BUNDLE..."
SIGN_ID="${SIGN_IDENTITY:-}"
if [[ -n "$SIGN_ID" ]]; then
    if ! codesign --force --deep --options runtime --sign "$SIGN_ID" "$APP_BUNDLE" 2>/dev/null; then
        echo "Warning: Developer ID signing failed (revoked or missing cert); falling back to ad-hoc signature."
        codesign --force --deep --sign - "$APP_BUNDLE"
    fi
else
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "==> Packaging $DMG_PATH..."
rm -f "$DMG_PATH" "${DMG_PATH}.sha256"
DMG_STAGING="$(mktemp -d)"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH"
rm -rf "$DMG_STAGING"

shasum -a 256 "$DMG_PATH" > "${DMG_PATH}.sha256"
echo "==> Done:"
ls -lh "$DMG_PATH" "${DMG_PATH}.sha256"
