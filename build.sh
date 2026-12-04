#!/bin/bash
# Builds build/Wingy.app (menu-bar app, no Dock icon).
# Usage: ./build.sh [--run]
set -euo pipefail
cd "$(dirname "$0")"

echo "› compiling"
swift build -c release --package-path mac

echo "› bundling"
APP=build/Wingy.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp mac/.build/release/Wingy "$APP/Contents/MacOS/Wingy"
cp mac/Info.plist "$APP/Contents/Info.plist"
cp -R web "$APP/Contents/Resources/web"

if [ ! -f build/AppIcon.icns ]; then
  echo "› icon"
  rm -rf build/AppIcon.iconset
  swift tools/make_icon.swift design/app-icon.svg build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "› signing (ad-hoc)"
codesign --force --deep --sign - "$APP"

echo "✓ built $APP"
if [ "${1:-}" = "--run" ]; then
  pkill -x Wingy 2>/dev/null && sleep 0.8 || true
  open "$APP"
fi
