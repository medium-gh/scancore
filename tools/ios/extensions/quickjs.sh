#!/usr/bin/env bash
# The JavaScript engine for the phone: quickjs.sh <simulator|device> <out file>.
# The same source as in the host's jar for computers (quickjs-kt, at the
# version of host/gradle/libs.versions.toml), as a library for a framework.
set -euo pipefail
TARGET=$1 OUT=$2
VERSION=$(sed -nE 's/^quickjs-jvm = "io.github.dokar3:quickjs-kt-jvm:([0-9.]+)"\r?$/\1/p' "$(dirname "$0")/../../../host/gradle/libs.versions.toml")
case $TARGET in
  simulator) SDK=iphonesimulator TRIPLE=arm64-apple-ios26.0-simulator ;;
  device) SDK=iphoneos TRIPLE=arm64-apple-ios26.0 ;;
esac
mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
WORK=$(mktemp -d)
git clone -q --depth 1 --branch "v$VERSION" --recurse-submodules --shallow-submodules https://github.com/dokar3/quickjs-kt "$WORK/kt"
cd "$WORK/kt/quickjs/native"
[ -f quickjs/VERSION ] || { echo "The engine's source has moved, look at quickjs.sh" >&2; exit 1; }
SOURCES=()
for FILE in quickjs/{cutils,dtoa,libregexp,libunicode,quickjs}.c common/*.c jni/*.c jni/mapping/*.c; do [ -f "$FILE" ] && SOURCES+=("$FILE"); done
# (winpthreads: only Windows' compiler needs it, and it hides the Mac's own pthread.h.)
INCLUDES=()
while read -r FOLDER; do INCLUDES+=("-I$FOLDER"); done < <(find . -name '*.h' -not -path '*winpthreads*' -exec dirname {} \; | sort -u)
xcrun --sdk "$SDK" clang -target "$TRIPLE" -isysroot "$(xcrun --sdk "$SDK" --show-sdk-path)" -dynamiclib -O2 -w -std=gnu11 -D_GNU_SOURCE \
  -DCONFIG_VERSION="\"$(cat quickjs/VERSION)\"" -DCONFIG_BIGNUM -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" "${INCLUDES[@]}" \
  -install_name @rpath/QuickJS.framework/QuickJS "${SOURCES[@]}" -o "$OUT"
strip -x "$OUT"
echo "$(nm -gU "$OUT" | grep -c ' _Java_') functions for Java, $(wc -c < "$OUT") bytes"
rm -rf "$WORK"
