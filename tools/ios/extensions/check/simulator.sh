#!/usr/bin/env bash
# Turns a new iPhone simulator on, with the newest iOS 26 there is.
set -euo pipefail
RUNTIME=$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.isAvailable and (.identifier | contains("iOS-26")))] | last | .identifier')
DEVICE=$(xcrun simctl create check "iPhone 17" "$RUNTIME")
echo "$RUNTIME $DEVICE"
xcrun simctl boot "$DEVICE"
xcrun simctl bootstatus "$DEVICE" > /dev/null
