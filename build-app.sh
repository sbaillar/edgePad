#!/bin/bash
# Build EdgePad.app (release) into ./build, version from ./VERSION. Signs with $SIGN_ID
# (default "EdgePad Dev", made by scripts/make-signing-identity.sh) so Accessibility permission
# survives rebuilds and installed copies accept the build as an update; SIGN_ID=- for ad-hoc.
# Accessibility permission is tied to the signature: with ad-hoc signing every rebuild
# needs re-approving in System Settings → Privacy & Security → Accessibility.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/EdgePad.app
VERSION="$(tr -d '[:space:]' < VERSION)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/EdgePad "$APP/Contents/MacOS/EdgePad"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R plugins "$APP/Contents/Resources/plugins"       # the catalog, for installing offline
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>casa.baillargeon.edgepad</string>
  <key>CFBundleName</key><string>EdgePad</string>
  <key>CFBundleExecutable</key><string>EdgePad</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSAppleEventsUsageDescription</key><string>EdgePad asks your browser for the address of the front tab, for gestures you set per website, and System Events to switch Dark Mode.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>casa.baillargeon.edgepad</string>
    <key>CFBundleURLSchemes</key><array><string>edgepad</string></array>
  </dict></array>
  <key>NSHumanReadableCopyright</key><string>https://github.com/sbaillar/edgePad</string>
</dict></plist>
PLIST
codesign --force --sign "${SIGN_ID:-EdgePad Dev}" --options runtime --entitlements EdgePad.entitlements "$APP"
echo "Built $APP $VERSION (signed: ${SIGN_ID:-EdgePad Dev})"
echo "Install: cp -R $APP /Applications/ && open /Applications/EdgePad.app"
