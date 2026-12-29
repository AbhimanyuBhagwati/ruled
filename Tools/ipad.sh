#!/bin/sh
# Builds the app, puts it on the connected iPad and starts it.
# Needs, once: an Apple account in Xcode (Settings > Accounts) and Developer Mode on the iPad
# (Settings > Privacy & Security). With a free Apple account the app opens for seven days.
#   Tools/ipad.sh                    build, install, start
#   Tools/ipad.sh install            build and install only
#   Tools/ipad.sh renew              the same with a new signature, which gives seven new days; the notes stay, and
#                                    are copied to this Mac first
#   Tools/ipad.sh copy [FOLDER]      copy the notes to this Mac (~/Ruled notes, one folder for each day)
#   Tools/ipad.sh putback FOLDER     put notes that were copied back on the iPad, beside those that are there
#   Tools/ipad.sh -measure YES       what follows is passed to the app, and what it says is shown
# RULED_TEAM=XXXXXXXXXX picks a signing team when Xcode knows several.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUNDLE=app.ruled.Ruled
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT

xcrun devicectl list devices --timeout 15 --json-output "$TMP/devices.json" >/dev/null 2>&1
IPAD=$(/usr/bin/python3 -I - "$TMP/devices.json" <<'PY'
import json, sys
try: devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devices = []
for d in devices:
    hw, conn, dev = (d.get(k, {}) for k in ("hardwareProperties", "connectionProperties", "deviceProperties"))
    if hw.get("deviceType") == "iPad" and hw.get("reality") == "physical" \
       and conn.get("pairingState") == "paired" and conn.get("tunnelState") != "unavailable":
        print(d["identifier"], hw["udid"], dev.get("developerModeStatus", "unknown"))
        break
PY
)
read -r ID UDID MODE <<EOF
$IPAD
EOF
TEAM=${RULED_TEAM:-$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null |
  sed -nE 's/.*teamID = "?([A-Z0-9]{10})"?;.*/\1/p' | head -1)}

ready=yes
[ -n "$ID" ] || { echo "MISSING: no iPad found. Plug it in, unlock it and tap Trust."; ready=no; }
[ -z "$ID" ] || [ "$MODE" = enabled ] || { echo "MISSING: Developer Mode is $MODE on the iPad (Settings > Privacy & Security > Developer Mode)."; ready=no; }
[ -n "$TEAM" ] || { echo "MISSING: no signing team. Sign in under Xcode > Settings > Accounts."; ready=no; }
[ $ready = yes ] || exit 1

# Copies the notes to a folder of their own, unless they are the same as in the newest copy.
# The first try after a pause can fail, the second works.
copy() {
  last=$(/bin/ls -dt "$1"/20*/ 2>/dev/null | head -1); last=${last%/}
  to="$1/$(date +%Y-%m-%d)"; n=2
  while [ -e "$to" ]; do to="$1/$(date +%Y-%m-%d) ($n)"; n=$((n + 1)); done
  for try in 1 2; do
    if xcrun devicectl device copy from --device "$ID" --domain-type appDataContainer --domain-identifier "$BUNDLE" \
         --source Documents/Notebooks --destination "$TMP/copy$try/Notebooks" --timeout 120 > "$TMP/copy.log" 2>&1; then
      if [ -n "$last" ] && diff -rq "$last/Notebooks" "$TMP/copy$try/Notebooks" >/dev/null 2>&1; then
        echo "Nothing new since the copy in $last"
        return 0
      fi
      mkdir -p "$1" && mv "$TMP/copy$try" "$to" || return 1
      echo "Copied $(find "$to" -name '*.ink' ! -name 'label.ink' | wc -l | tr -d ' ') written pages to $to"
      return 0
    fi
  done
  return 1
}

case "$1" in
copy)
  copy "${2:-$HOME/Ruled notes}" || { grep -i error "$TMP/copy.log" | head -3; echo "The notes could not be copied."; exit 1; }
  exit 0 ;;
putback)
  [ -d "$2/Notebooks" ] || { echo "Say which folder: Tools/ipad.sh putback FOLDER (it has \"Notebooks\" in it)."; exit 2; }
  for book in "$2"/Notebooks/*/; do
    xcrun devicectl device copy to --device "$ID" --domain-type appDataContainer --domain-identifier "$BUNDLE" \
      --source "$book" --destination "${RULED_PLACE:-Documents/Notebooks}/$(basename "$book")" --timeout 120 > "$TMP/copy.log" 2>&1 ||
      { grep -i error "$TMP/copy.log" | head -3; echo "The notes could not be put back."; exit 1; }
  done
  echo "Put back. Close Ruled on the iPad and open it again."
  exit 0 ;;
renew)
  echo "Copying the notes..."
  if xcrun devicectl device info apps --device "$ID" --bundle-id "$BUNDLE" --timeout 30 2>/dev/null | grep -q "$BUNDLE"; then
    copy "$HOME/Ruled notes" || echo "The notes could not be copied. They stay on the iPad."
  fi
  # Xcode uses the old signature until its last hour. Without it, it asks Apple for a new one.
  for p in "$PROFILES"/*.mobileprovision; do
    [ "$(security cms -D -i "$p" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null)" = "$TEAM.$BUNDLE" ] || continue
    mkdir -p "$TMP/old" && mv "$p" "$TMP/old/"
  done ;;
esac

echo "Building..."
xcodebuild -project Ruled.xcodeproj -scheme Ruled -configuration Release \
  -destination "id=$UDID" -derivedDataPath build/ipad -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_IDENTITY="Apple Development" build > "$TMP/build.log" 2>&1 || {
  grep -E "error|BUILD" "$TMP/build.log" | sort -u
  [ ! -d "$TMP/old" ] || mv "$TMP/old/"* "$PROFILES/"
  exit 1; }
APP=build/ipad/Build/Products/Release-iphoneos/Ruled.app
echo "Installing..."
xcrun devicectl device install app --device "$ID" "$APP" > "$TMP/install.log" 2>&1 || { grep -iE "error|reason" "$TMP/install.log" | head -5; exit 1; }
UNTIL=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null)
echo "Installed. It opens until $UNTIL (UTC)."
[ "$1" = install ] || [ "$1" = renew ] && exit 0
echo "Starting..."
if [ $# -gt 0 ]; then
  exec xcrun devicectl device process launch --terminate-existing --console --device "$ID" "$BUNDLE" "$@"
fi
xcrun devicectl device process launch --terminate-existing --device "$ID" "$BUNDLE" > "$TMP/launch.log" 2>&1 || {
  grep -iE "error|reason|denied|trust|locked" "$TMP/launch.log" | head -8
  echo "It is installed but would not start. Unlock the iPad. If it says the developer is not trusted, allow it in Settings > General > VPN & Device Management."; exit 1; }
echo "Started."
