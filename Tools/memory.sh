#!/bin/sh
# Does everything in the app five times over on a simulator and reads the memory it holds after each round. It has to
# stay level. The pictures for the graphics chip are held by helpers of the simulators (SimMetalHost), so those are read
# too: shut the other simulators down first.
# Needs the notebooks of Tools/demo.sh.
#   Tools/memory.sh SIMULATOR [ROUNDS]
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
[ -n "$1" ] || { echo "Say which simulator: Tools/memory.sh SIMULATOR"; exit 2; }
PLACE=$(mktemp -d) || exit 1
RUN=$(/bin/ls -t build/Build/Products/*.xctestrun | head -1)
TEST_RUNNER_ROUNDS=${2:-5} xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$1" -resultBundlePath "$PLACE/r.xcresult" \
  -parallel-testing-enabled NO -only-testing:RuledUITests/OldNotebooks/testRounds > "$PLACE/log.txt" 2>&1 &
JOB=$!
seen=0
while kill -0 $JOB 2>/dev/null; do
  now=$(grep -c "^ROUND" "$PLACE/log.txt")
  if [ "$now" -gt "$seen" ]; then
    seen=$now
    P=$(xcrun simctl spawn "$1" launchctl list | awk '/UIKitApplication:app.ruled.Ruled/ { print $1 }')
    size() { footprint "$1" 2>/dev/null | awk '/Footprint:/ { for (i = 1; i <= NF; i++) if ($i == "Footprint:") print $(i + 1), $(i + 2) }'; }
    echo "round $seen: app $(size "$P"), pictures$(for h in $(pgrep SimMetalHost); do printf ' %s' "$(size "$h")"; done)"
  fi
  sleep 0.3
done
grep -E "error:|Test Case.*(passed|failed)" "$PLACE/log.txt" | cut -c1-300
