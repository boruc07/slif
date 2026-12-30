#!/bin/bash
# Builds Slif.app, installs it to ~/Applications and starts it.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

swift build -c release --product Slif
app=dist/Slif.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Slif" "$app/Contents/MacOS/Slif"
swift scripts/make-icon.swift dist/Slif.iconset
iconutil -c icns dist/Slif.iconset -o "$app/Contents/Resources/Slif.icns"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Slif</string>
  <key>CFBundleIdentifier</key><string>dev.slif.app</string>
  <key>CFBundleExecutable</key><string>Slif</string>
  <key>CFBundleIconFile</key><string>Slif</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <!-- Menu bar app: no Dock icon -->
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

# A real certificate keeps the Accessibility permission between rebuilds.
# Without one, macOS treats every rebuild as a new app.
identity=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"

pkill -x Slif || true
mkdir -p ~/Applications
rm -rf ~/Applications/Slif.app
cp -R "$app" ~/Applications/Slif.app
open ~/Applications/Slif.app
echo "Installed ~/Applications/Slif.app"
