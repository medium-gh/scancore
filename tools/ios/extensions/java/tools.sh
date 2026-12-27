#!/usr/bin/env bash
# The Java that packs the modules for the phone (jmod, jlink), on Linux:
# tools.sh <new folder>. It has to be of the same source as the phone's.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/source.sh"
mkdir -p "$1" && OUT=$(cd "$1" && pwd)
WORK=${WORK:-$PWD/java-work}
mkdir -p "$WORK" && cd "$WORK"
[ -d mobile/make ] || get_java mobile
cd mobile
bash configure --with-conf-name=tools --with-boot-jdk="$JAVA_HOME" --with-version-string="$JAVA_VERSION" \
  --with-native-debug-symbols=none --disable-warnings-as-errors --enable-headless-only
make CONF=tools jdk-image
mkdir -p "$OUT/jdk"
tar -C build/tools/images/jdk --exclude=./demo --exclude=./man --exclude=./legal --exclude=./lib/src.zip -cf - . | tar -C "$OUT/jdk" -xf -
"$OUT/jdk/bin/java" -version
