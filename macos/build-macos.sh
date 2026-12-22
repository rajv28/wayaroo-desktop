#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAC="$ROOT/macos"
DIST="$ROOT/dist"
SRC="$MAC/Sources/WayarooDesktopMac.swift"
ICON_SRC="${1:-$ROOT/../akoy/public/apple-touch-icon.png}"
VER="1.11.0"

BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

mkdir -p "$DIST"
APP="$DIST/Wayaroo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Generate AppIcon.icns from Wayaroo PNG
ICONSET="$BUILD_TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z "$sz2" "$sz2" "$ICON_SRC" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Compile Universal Binary (arm64 + x86_64) targeting macOS 13.0+
echo "Compiling arm64..."
/usr/bin/swiftc -O -swift-version 5 -target arm64-apple-macos13.0 "$SRC" -o "$BUILD_TMP/Wayaroo-arm64" \
  -framework AppKit -framework WebKit -framework CoreLocation -framework UserNotifications -framework CryptoKit
echo "Compiling x86_64..."
/usr/bin/swiftc -O -swift-version 5 -target x86_64-apple-macos13.0 "$SRC" -o "$BUILD_TMP/Wayaroo-x86_64" \
  -framework AppKit -framework WebKit -framework CoreLocation -framework UserNotifications -framework CryptoKit

echo "Creating universal binary..."
/usr/bin/lipo -create "$BUILD_TMP/Wayaroo-arm64" "$BUILD_TMP/Wayaroo-x86_64" -output "$APP/Contents/MacOS/Wayaroo"
chmod +x "$APP/Contents/MacOS/Wayaroo"
cp "$MAC/Info.plist" "$APP/Contents/Info.plist"

# Ad-hoc signature (never touches macOS Keychain)
codesign --force --deep --sign - "$APP"

echo "Running binary self-test..."
"$APP/Contents/MacOS/Wayaroo" --self-test
file "$APP/Contents/MacOS/Wayaroo"

# Package DMG (drag-to-Applications)
DMG_STAGE="$BUILD_TMP/dmg"
mkdir -p "$DMG_STAGE"
cp -R "$APP" "$DMG_STAGE/Wayaroo.app"
ln -s /Applications "$DMG_STAGE/Applications"
DMG_OUT="$DIST/Wayaroo-${VER}-macOS-universal.dmg"
rm -f "$DMG_OUT"
hdiutil create -volname "Wayaroo" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT" >/dev/null

# Package PKG installer
PKG_OUT="$DIST/Wayaroo-${VER}-macOS-universal.pkg"
rm -f "$PKG_OUT"
pkgbuild --component "$APP" --install-location /Applications "$PKG_OUT" >/dev/null

ls -lh "$DMG_OUT" "$PKG_OUT"
echo "MACOS_BUILD_COMPLETE"
