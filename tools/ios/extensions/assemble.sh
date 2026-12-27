#!/usr/bin/env bash
# Puts Java, the JavaScript engine and the host into the built helper:
# assemble.sh <Carrier.app> <folder with Java and home> <QuickJS> <host/ios/build/host> <simulator|device> <out app> [<extensions> <check.jar>]
# With the last two (simulator) the app can check itself.
set -euo pipefail
APP=$1 JAVA=$2 ENGINE=$3 HOST=$4 TARGET=$5 OUT=$6
rm -rf "$OUT" && mkdir -p "$(dirname "$OUT")" && cp -R "$APP" "$OUT"
HELPER=$OUT/Extensions/ExtensionHelper.appex
PLATFORM=iPhoneSimulator; [ "$TARGET" = device ] && PLATFORM=iPhoneOS
framework() { # <name> <library>
  mkdir -p "$HELPER/Frameworks/$1.framework"
  cp "$2" "$HELPER/Frameworks/$1.framework/$1"
  cat > "$HELPER/Frameworks/$1.framework/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$1</string>
<key>CFBundleIdentifier</key><string>com.mediumdev.scancore.$1</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>$1</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>$PLATFORM</string></array>
<key>MinimumOSVersion</key><string>26.0</string>
</dict></plist>
PLIST
}
framework Java "$JAVA/Java"
# Java takes the folder "lib" beside its library as its home.
cp -R "$JAVA/home" "$HELPER/Frameworks/Java.framework/lib"
framework QuickJS "$ENGINE"
cp -R "$HOST" "$HELPER/host"
if [ -n "${7:-}" ]; then
  cp -R "$7" "$OUT/extensions"
  cp "$8" "$HELPER/host/jars/zz-check.jar"
fi
# For a real iPhone the tool that installs it signs everything.
[ "$TARGET" = device ] && exit 0
for PART in "$HELPER"/Frameworks/*.framework "$HELPER" "$OUT"/Frameworks/*.framework "$OUT"; do codesign --force --sign - "$PART"; done
