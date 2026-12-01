#!/bin/bash
# Builds QuickNote.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN=".build/release/QuickNote"
APP="build/QuickNote.app"

rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset
cp "$BIN" "$APP/Contents/MacOS/QuickNote"
cp Info.plist "$APP/Contents/Info.plist"
cp Assets/MenuBarIcon.svg "$APP/Contents/Resources/MenuBarIcon.svg"

# Render the app icon from the Figma SVG onto the macOS icon grid, then pack it as .icns
"$BIN" --render-icon Assets/AppIcon.svg build/icon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/QuickNote.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/QuickNote.app"
fi
