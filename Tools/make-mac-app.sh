#!/bin/sh
# Makes "Ruled for iPad.app": an icon on the Mac to click when the seven days of a free Apple account are over. It puts
# Ruled on the iPad again and copies the notes to this Mac. The typed way, Tools/ipad.sh renew, does the same.
#   Tools/make-mac-app.sh            makes ~/Applications/Ruled for iPad.app
#   Tools/make-mac-app.sh FOLDER     makes it in FOLDER instead
# To remove it again, put the app in the Bin. Nothing else is installed.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WHERE="${1:-$HOME/Applications}"
APP="$WHERE/Ruled for iPad.app"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
NEW="$WORK/new.app"
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources" "$WORK/icon.iconset"

xcrun swiftc -O -o "$NEW/Contents/MacOS/Ruled for iPad" "$ROOT/Tools/MacApp/main.swift" "$ROOT"/Ruled/Engine/*.swift "$ROOT"/Ruled/Notebook/*.swift
cp "$ROOT/Ruled/Resources/paper.tile" "$NEW/Contents/Resources/"
xcrun swift "$ROOT/Tools/MacApp/icon.swift" "$ROOT/Ruled/Assets.xcassets/AppIcon.appiconset/icon.png" "$WORK/icon.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon.png" --out "$WORK/icon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$WORK/icon.png" --out "$WORK/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/icon.iconset" -o "$NEW/Contents/Resources/Ruled.icns"
cat > "$NEW/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Ruled for iPad</string>
  <key>CFBundleDisplayName</key><string>Ruled for iPad</string>
  <key>CFBundleIdentifier</key><string>app.ruled.renewal</string>
  <key>CFBundleExecutable</key><string>Ruled for iPad</string>
  <key>CFBundleIconFile</key><string>Ruled</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>RuledProject</key><string>$ROOT</string>
</dict>
</plist>
PLIST
codesign --force -s - "$NEW" >/dev/null 2>&1
mkdir -p "$WHERE"
# Only ever its own app is replaced.
if [ -e "$APP" ]; then
  [ "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist" 2>/dev/null)" = app.ruled.renewal ] || { echo "There is another app at $APP."; exit 1; }
  mv "$APP" "$WORK/old.app"
fi
mv "$NEW" "$APP"
touch "$APP"
echo "Made $APP"
