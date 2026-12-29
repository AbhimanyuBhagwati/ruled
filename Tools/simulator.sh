#!/bin/sh
# Builds the app, puts it on an iPad simulator and starts it. What follows is passed to the app.
#   Tools/simulator.sh                         an iPad with the same screen as a 12.9-inch iPad Pro
#   RULED_DEVICE="iPad Air 11-inch (M3)" Tools/simulator.sh -finger YES
#       -finger YES   a finger writes (the simulator has no Pencil); the outer edges turn the page
#       -notes NAME   other notes than the usual ones
set -e
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
DEVICE="${RULED_DEVICE:-iPad Air 13-inch (M4)}"
xcodebuild -project Ruled.xcodeproj -scheme Ruled -configuration Debug -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error|warning: [^M]|BUILD FAILED" | sort -u
xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE" >/dev/null
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/Ruled.app
xcrun simctl terminate "$DEVICE" app.ruled.Ruled 2>/dev/null || true
xcrun simctl launch "$DEVICE" app.ruled.Ruled "$@"
