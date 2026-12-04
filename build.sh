#!/bin/bash
# Builds build/Wingy.app (menu-bar app, no Dock icon).
# Usage: ./build.sh [--run] [--without-chat]
#   --without-chat  leaves the Chat buddy (microphone + local AI) out of the app completely
set -euo pipefail
cd "$(dirname "$0")"

RUN=0; FLAGS=()
for arg in "$@"; do
  case "$arg" in
    --run) RUN=1 ;;
    --without-chat) FLAGS=(-Xswiftc -DNO_CHAT); echo "› building WITHOUT chat buddy" ;;
  esac
done

echo "› compiling"
swift build -c release --package-path mac ${FLAGS[@]+"${FLAGS[@]}"}

echo "› bundling"
APP=build/Wingy.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/design"
cp mac/.build/release/Wingy "$APP/Contents/MacOS/Wingy"
cp mac/Info.plist "$APP/Contents/Info.plist"
cp -R web "$APP/Contents/Resources/web"
python3 tools/bundle_board.py >/dev/null
cp design/wingy-board.html "$APP/Contents/Resources/design/"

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
if [ "$RUN" = 1 ]; then
  pkill -x Wingy 2>/dev/null && sleep 0.8 || true
  open "$APP"
fi
