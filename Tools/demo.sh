#!/bin/sh
# Puts fresh notebooks for trying things out into the app on a simulator, as its notes called "demo": a thick one, one
# with a very full page, a damaged one, and one without its list of pages. The app has to be installed there.
#   Tools/demo.sh [SIMULATOR]
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
DEVICE="${1:-booted}"
mkdir -p build/demo
xcrun swiftc -O -o build/demo/demo Tools/Demo/main.swift Ruled/Engine/*.swift Ruled/Notebook/*.swift || exit 1
NEW=$(mktemp -d) || exit 1
build/demo/demo "$NEW/notes" >/dev/null || exit 1
xcrun simctl terminate "$DEVICE" app.ruled.Ruled 2>/dev/null
PLACE=$(xcrun simctl get_app_container "$DEVICE" app.ruled.Ruled data 2>/dev/null)
# Only ever inside the container of the app on a simulator.
case "$PLACE" in
  */CoreSimulator/Devices/*/data/Containers/Data/Application/*) ;;
  *) echo "The app is not on that simulator."; exit 1 ;;
esac
OLD="$PLACE/Library/Caches/test-demo"
[ ! -d "$OLD" ] || mv "$OLD" "$NEW/old"
mkdir -p "$PLACE/Library/Caches"
mv "$NEW/notes" "$OLD"
