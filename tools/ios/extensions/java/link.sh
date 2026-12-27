#!/usr/bin/env bash
# One library of all of Java's: link.sh <simulator|device> <parts of build.sh> <out file>
set -euo pipefail
TARGET=$1 PARTS=$2 OUT=$3
case $TARGET in
  simulator) SDK=iphonesimulator TRIPLE=arm64-apple-ios26.0-simulator ;;
  device) SDK=iphoneos TRIPLE=arm64-apple-ios26.0 ;;
esac
# Whole, because Java looks its functions up by name when it runs.
WHOLE=()
for NAME in jvm java verify jimage zip net nio; do
  if [ -f "$PARTS/static/lib$NAME.a" ]; then WHOLE+=("-Wl,-force_load,$PARTS/static/lib$NAME.a"); fi
done
xcrun --sdk "$SDK" clang++ -target "$TRIPLE" -isysroot "$(xcrun --sdk "$SDK" --show-sdk-path)" -dynamiclib -O2 \
  -install_name @rpath/Java.framework/Java "${WHOLE[@]}" "$PARTS/static/libffi.a" -lz -lobjc \
  -framework CoreFoundation -framework CFNetwork -framework Foundation -framework Security -framework CoreServices -framework SystemConfiguration \
  -o "$OUT"
strip -x "$OUT"
ls -l "$OUT"
nm -gU "$OUT" > "$OUT.names"
grep -E ' _(JNI_CreateJavaVM|JNI_OnLoad_.*|JIMAGE_Open)$' "$OUT.names" || true
echo "$(grep -c ' _Java_' "$OUT.names") functions for Java's classes"
