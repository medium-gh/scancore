#!/usr/bin/env bash
# Runs the check app in the simulator that is on:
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
start() { # <name> <arguments…>
  local NAME=$1; shift
  xcrun simctl launch --console-pty booted "$ID" "$@" > "$OUT/$NAME.txt" 2>&1 &
  local LAUNCH=$!
  for _ in $(seq "$LIMIT"); do
    kill -0 $LAUNCH 2> /dev/null || break
    sleep 1
  done
  kill $LAUNCH 2> /dev/null
  xcrun simctl terminate booted "$ID" 2> /dev/null
}
start phone --phone
start host --port 8123
kill $SITE 2> /dev/null
sleep 1
cat "$OUT/phone.txt" "$OUT/host.txt" | grep -a '^RESULT' | tr -d '\r' > "$OUT/results.txt"
grep -aE '^(ok|WRONG) ' "$OUT/phone.txt"
cat "$OUT/results.txt"
find "$HOME/Library/Developer/CoreSimulator/Devices" \( -path '*/host/page.png' -o -path '*/host/note.png' \) -exec cp {} "$OUT/" \; 2> /dev/null
cp ~/Library/Logs/DiagnosticReports/Check*.ips "$OUT/" 2> /dev/null
if grep -q '"ok":true.*"step":"end"' "$OUT/results.txt" && grep -q '"good":true,"step":"phone"' "$OUT/results.txt"; then exit 0; fi
echo "--- not right; the console and what the system said:"
tail -40 "$OUT/phone.txt" "$OUT/host.txt"
xcrun simctl spawn booted log show --style compact --start "$SINCE" --predicate 'process == "Check"' > "$OUT/system.txt" 2>&1
grep -aiE 'error|fail|denied|invalid' "$OUT/system.txt" | cut -c1-400 | tail -40
exit 1
