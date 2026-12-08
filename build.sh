#!/bin/bash
# Builds build/Wingy.app (menu-bar app, no Dock icon).
# Usage: ./build.sh [--run] [--release] [--without-chat]
#   --run      quit any running Wingy and open the new build
#   --release  universal binary (Apple Silicon + Intel) and a zip in build/ ready to upload
#   --without-chat  leaves the Chat buddy (microphone + local AI) out of the app completely
set -euo pipefail
cd "$(dirname "$0")"

RUN=0; RELEASE=0; FLAGS=()
for arg in "$@"; do
  case "$arg" in
    --run) RUN=1 ;;
    --release) RELEASE=1 ;;
    --without-chat) FLAGS=(-Xswiftc -DNO_CHAT); echo "› building WITHOUT chat buddy" ;;
    *) echo "unknown option: $arg"; exit 1 ;;
  esac
done

echo "› compiling"
if [ "$RELEASE" = 1 ]; then
  swift build -c release --package-path mac --arch arm64 --arch x86_64 ${FLAGS[@]+"${FLAGS[@]}"}
  BIN=mac/.build/out/Products/Release/Wingy
  [ -f "$BIN" ] || BIN=mac/.build/apple/Products/Release/Wingy
else
  swift build -c release --package-path mac ${FLAGS[@]+"${FLAGS[@]}"}
  BIN=mac/.build/release/Wingy
fi

echo "› bundling"
APP=build/Wingy.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/design"
cp "$BIN" "$APP/Contents/MacOS/Wingy"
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

if [ "$RELEASE" = 1 ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" mac/Info.plist)
  EDITION=${WINGY_EDITION:-Full}
  ZIP="build/Wingy-$EDITION-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  echo "✓ packaged $ZIP ($(lipo -archs "$APP/Contents/MacOS/Wingy"))"
fi

if [ "$RUN" = 1 ]; then
  pkill -x Wingy 2>/dev/null && sleep 0.8 || true
  open "$APP"
fi
