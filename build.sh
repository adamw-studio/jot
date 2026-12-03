#!/bin/bash
# Builds Jot.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN=".build/release/QuickNote"
APP="build/Jot.app"

rm -rf "$APP" build/AppIcon.icon
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.icon/Assets
cp "$BIN" "$APP/Contents/MacOS/Jot"
cp Info.plist "$APP/Contents/Info.plist"
cp Assets/MenuBarIcon.svg Assets/AppIcon.svg Assets/AppIcon-Dark.svg Assets/LaunchIcon.svg Assets/LaunchIcon-Dark.svg Assets/MiniJotBubble.svg Assets/MiniJotScribble.svg "$APP/Contents/Resources/"

# App icon, light and dark (Figma: AppIcon.svg / AppIcon-Dark.svg). Each SVG is rendered edge to
# edge (square tile; macOS applies its own icon shape) into an Icon Composer icon that picks the
# light or dark art by appearance, then compiled to Assets.car (+ AppIcon.icns for older macOS).
for pair in "AppIcon.svg:Light" "AppIcon-Dark.svg:Dark"; do
  svg="${pair%%:*}"; name="${pair#*:}"
  sed 's/rx="20"/rx="0"/g' "Assets/$svg" > "build/$name.svg"
  "$BIN" --render-layer "build/$name.svg" "build/AppIcon.icon/Assets/$name.png"
done
cp Assets/AppIcon.icon.json build/AppIcon.icon/icon.json
# (absolute paths: actool runs as a background service that doesn't share this shell's folder)
xcrun actool "$PWD/build/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 15.0 --app-icon AppIcon \
  --output-partial-info-plist "$PWD/build/icon-info.plist" >/dev/null
[[ -f "$APP/Contents/Resources/Assets.car" ]] || { echo "App icon compile failed" >&2; exit 1; }

codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Jot.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Jot.app"
fi
