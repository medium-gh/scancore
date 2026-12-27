#!/usr/bin/env bash
# What goes into the app, laid out as it lies there:
# assemble.sh <simulator|device> <built libraries> <folder with Java and home> <host/ios/build/host> <new folder>
set -euo pipefail
TARGET=$1 LIBRARIES=$2 JAVA=$3 HOST=$4 OUT=$5
. "$(dirname "$0")/target.sh"
rm -rf "$OUT" && mkdir -p "$OUT/Frameworks"
for NAME in ExtensionRunner QuickJS SQLite; do framework $NAME "$LIBRARIES/$NAME" "$OUT/Frameworks"; done
framework Java "$JAVA/Java" "$OUT/Frameworks"
# Java takes the folder "lib" beside its library as its home.
cp -R "$JAVA/home" "$OUT/Frameworks/Java.framework/lib"
cp -R "$HOST" "$OUT/ExtensionHost"
find "$OUT" -maxdepth 3
