#!/usr/bin/env bash
# Runs the assembled app's checks in the simulator that is on:
# try.sh <app> <out> [seconds]. The results are in <out>/results.txt.
set -uo pipefail
APP=$1 OUT=$2 LIMIT=${3:-600}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
ID=$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")
xcrun simctl uninstall booted "$ID" 2> /dev/null
SINCE=$(date '+%Y-%m-%d %H:%M:%S')
xcrun simctl install booted "$APP" 2>&1 | tee "$OUT/install.txt"
node "$HERE/../host/fixtures.js" 8123 > "$OUT/requests.txt" &
SITE=$!
xcrun simctl launch --console-pty booted "$ID" --port 8123 > "$OUT/console.txt" 2>&1 &
LAUNCH=$!
for _ in $(seq "$LIMIT"); do
  kill -0 $LAUNCH 2> /dev/null || break
  sleep 1
done
kill $LAUNCH $SITE 2> /dev/null
sleep 1
grep -a '^RESULT' "$OUT/console.txt" | tr -d '\r' > "$OUT/results.txt"
cat "$OUT/results.txt"
# The helper must not outlive the app.
ps -axo pid,command | grep -a 'ExtensionHelper.appex/' | grep -v grep > "$OUT/left-running.txt"
echo "helpers still running after the app: $(wc -l < "$OUT/left-running.txt")"
xcrun simctl terminate booted "$ID" 2> /dev/null
find "$HOME/Library/Developer/CoreSimulator/Devices" \( -path '*/Caches/extensions/*.log' -o -path '*/host/page.png' -o -path '*/host/note.png' \) -exec cp {} "$OUT/" \; 2> /dev/null
cp ~/Library/Logs/DiagnosticReports/{Carrier,ExtensionHelper}*.ips "$OUT/" 2> /dev/null
if grep -q '"ok":true' "$OUT/results.txt"; then exit 0; fi
echo "--- not right; the console and what the system said:"
tail -40 "$OUT/console.txt"
xcrun simctl spawn booted log show --style compact --start "$SINCE" --predicate \
  'eventMessage CONTAINS[c] "mediumdev.scancore" OR process == "Carrier" OR process == "ExtensionHelper"' > "$OUT/system.txt" 2>&1
grep -aiE 'error|fail|denied|invalid|extension' "$OUT/system.txt" | cut -c1-400 | tail -40
exit 1
