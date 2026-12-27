#!/usr/bin/env bash
# SCANCORE in an iPhone's simulator: ios-simulator.sh <SCANCORE.app> <out>. Opens
# a comic and a book (tests/app/Smoke.qml), then its pages with a picture of
# the screen each (tests/app/Phone.qml). On a Mac with an Intel processor:
# Qt for iOS has no simulator libraries for the others.
set -uo pipefail
APP=$1
mkdir -p "$2" && OUT=$(cd "$2" && pwd)
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
RUNTIME=$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.isAvailable and .platform == "iOS")] | last | .identifier')
TYPE=$(xcrun simctl list runtimes --json | jq -r --arg id "$RUNTIME" '.runtimes[] | select(.identifier == $id) | [.supportedDeviceTypes[] | select(.name | test("^iPhone 1[5-9]$"))] | last | .identifier')
DEVICE=$(xcrun simctl create SCANCORE "$TYPE" "$RUNTIME")
echo "$RUNTIME $TYPE $DEVICE"
xcrun simctl boot "$DEVICE"
xcrun simctl bootstatus "$DEVICE" > /dev/null
xcrun simctl install "$DEVICE" "$APP" || exit 1
ID=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
# <name> <start instructions> <seconds> <the line that ends it>
run() {
  local LOG=$OUT/$1.txt SEEN=0 LAUNCH NAMES
  SIMCTL_CHILD_QT_FORCE_STDERR_LOGGING=1 SIMCTL_CHILD_SCANCORE_START=$2 xcrun simctl launch --console-pty "$DEVICE" "$ID" > "$LOG" 2>&1 &
  LAUNCH=$!
  for _ in $(seq "$(($3 * 2))"); do
    kill -0 $LAUNCH 2> /dev/null || break
    NAMES=($(grep -ao 'SHOT [a-z-]*' "$LOG" | cut -d' ' -f2))
    if [ "${#NAMES[@]}" -gt $SEEN ]; then
      xcrun simctl io "$DEVICE" screenshot "$OUT/$1-$SEEN-${NAMES[$SEEN]}.png" > /dev/null 2>&1
      SEEN=$((SEEN + 1))
    fi
    sleep 0.5
  done
  [ -s "$OUT/$1-0-home.png" ] || xcrun simctl io "$DEVICE" screenshot "$OUT/$1-end.png" > /dev/null 2>&1
  kill $LAUNCH 2> /dev/null
  xcrun simctl terminate "$DEVICE" "$ID" 2> /dev/null
  grep -aE 'SMOKE|PHONE|SHOT|Error|error' "$LOG" | tr -d '\r' | cut -c1-300 | head -60
  grep -aqE "$4" "$LOG"
}
STATUS=0
run smoke "{\"probe\":\"file://$ROOT/tests/app/Smoke.qml\",\"noPlayer\":true,\"fixtures\":\"$ROOT/tests/fixtures\",\"out\":\"$OUT\"}" 180 'SMOKE ([0-9]+) of \1 worked' || STATUS=1
run phone "{\"probe\":\"file://$ROOT/tests/app/Phone.qml\"}" 120 'PHONE done' || STATUS=1
cp ~/Library/Logs/DiagnosticReports/scancore*.ips "$OUT/" 2> /dev/null
exit $STATUS
