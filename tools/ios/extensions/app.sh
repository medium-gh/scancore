#!/usr/bin/env bash
# The helper and the link framework in the app that carries them, without
# Java: app.sh <iphonesimulator|iphoneos> <out>. Needs xcodegen and a JDK
# (jni.h).
set -euo pipefail
SDK=$1
mkdir -p "$2" && OUT=$(cd "$2" && pwd)
cd "$(dirname "$0")"
xcodegen generate --quiet --spec project.yml
SIGNING=()
[ "$SDK" = iphoneos ] && SIGNING=(CODE_SIGNING_ALLOWED=NO)
xcodebuild -project Carrier.xcodeproj -target Carrier -configuration Release -sdk "$SDK" ARCHS=arm64 \
  JNI_HEADERS="$JAVA_HOME/include" SYMROOT="$OUT/build" OBJROOT="$OUT/objects" ${SIGNING[@]+"${SIGNING[@]}"} build > "$OUT/xcodebuild.log" 2>&1 || {
  grep -E 'error:|warning: .*xtension' "$OUT/xcodebuild.log" | sort -u | head -40
  tail -30 "$OUT/xcodebuild.log"
  exit 1
}
grep -E 'warning:' "$OUT/xcodebuild.log" | sort -u | head -20 || true
rm -rf "$OUT/Carrier.app"
cp -R "$OUT/build/Release-$SDK/Carrier.app" "$OUT/Carrier.app"
find "$OUT/Carrier.app" | sed "s|$OUT/||"
# What the build wrote about the extension point, on both sides.
find "$OUT/Carrier.app" \( -name '*.appexpt' -o -path '*Extensions/*Info.plist' \) -print -exec plutil -p {} \;
