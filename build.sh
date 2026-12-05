#!/bin/bash
# Build InzoneBar.app (menu bar app) and install it to ~/Applications
set -euo pipefail
cd "$(dirname "$0")"
# Universal binary (Apple Silicon + Intel)
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/InzoneBar"
APP="build/InzoneBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/InzoneBar"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.inzonebar</string>
  <key>CFBundleName</key><string>InzoneBar</string>
  <key>CFBundleExecutable</key><string>InzoneBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.2</string>
  <key>NSAudioCaptureUsageDescription</key><string>InzoneBar uses this to apply EQ to audio sent to INZONE H9 II - Game.</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
if [ "${1:-}" = "--package" ]; then
  VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
  STAGE=build/dmg
  rm -rf "$STAGE" "build/InzoneBar-$VER.dmg"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "InzoneBar $VER" -srcfolder "$STAGE" -ov -format UDZO "build/InzoneBar-$VER.dmg" >/dev/null
  rm -rf "$STAGE"
  echo "Packaged: build/InzoneBar-$VER.dmg"
  exit 0
fi
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/InzoneBar.app"
cp -R "$APP" "$HOME/Applications/"
echo "Installed: $HOME/Applications/InzoneBar.app"
echo "Run:       open ~/Applications/InzoneBar.app"
