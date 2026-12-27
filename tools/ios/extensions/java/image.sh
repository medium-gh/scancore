#!/usr/bin/env bash
# Java's home for the phone out of its compiled modules:
# image.sh <parts of build.sh> <out of tools.sh> <new folder>. Without the
# tools the modules go in as plain folders: larger and slower to start, but
# Java reads them as well.
set -euo pipefail
. "$(dirname "$0")/source.sh"
PARTS=$1 TOOLS=$2 OUT=$3
mkdir -p "$(dirname "$OUT")"
if [ -x "$TOOLS/jdk/bin/jlink" ]; then
  JMODS=$(mktemp -d)
  for M in $JAVA_MODULES; do
    FLAGS=()
    if [ -d "$PARTS/conf/$M" ]; then FLAGS+=(--config "$PARTS/conf/$M"); fi
    if [ -d "$PARTS/libs/$M" ]; then FLAGS+=(--libs "$PARTS/libs/$M"); fi
    "$TOOLS/jdk/bin/jmod" create --class-path "$PARTS/modules/$M" "${FLAGS[@]}" --module-version 28 --target-platform ios-aarch64 "$JMODS/$M.jmod"
  done
  "$TOOLS/jdk/bin/jlink" --module-path "$JMODS" --add-modules "${JAVA_MODULES// /,}" --strip-java-debug-attributes --no-header-files --no-man-pages --output "$OUT"
else
  echo "No jlink: the modules stay plain folders"
  mkdir -p "$OUT/lib" "$OUT/conf"
  cp -R "$PARTS/modules" "$OUT/modules"
  for M in $JAVA_MODULES; do
    if [ -d "$PARTS/libs/$M" ]; then cp -R "$PARTS/libs/$M/." "$OUT/lib/"; fi
    if [ -d "$PARTS/conf/$M" ]; then cp -R "$PARTS/conf/$M/." "$OUT/conf/"; fi
  done
fi
find "$OUT" -maxdepth 2
du -sh "$OUT"
