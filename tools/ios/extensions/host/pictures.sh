#!/usr/bin/env bash
# The picture and text functions that Java gets on a Mac, whose system has the same
# ones: pictures.sh <host/ios/build/host> <out>. Needs JAVA_HOME.
set -euo pipefail
JARS=$(cd "$1" && pwd)
mkdir -p "$2" && OUT=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."
. java/source.sh
clang -dynamiclib -O2 -Wall -Wextra -Werror -DSCANCORE_PICTURES_LIBRARY -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" Runner/Pictures.c \
  -framework CoreFoundation -framework CoreGraphics -framework CoreText -framework ImageIO -o "$OUT/libpictures.dylib"
CLASSPATH=$(printf '%s:' "$JARS"/jars/*.jar)
mkdir -p "$OUT/classes"
"$JAVA_HOME/bin/javac" -nowarn -proc:none -encoding UTF-8 -cp "$CLASSPATH" -d "$OUT/classes" host/PicturesCheck.java host/PhoneCheck.java
"$JAVA_HOME/bin/java" --limit-modules "${JAVA_MODULES// /,}" -Dscancore.pictures="$OUT/libpictures.dylib" -cp "$OUT/classes:$CLASSPATH" PicturesCheck --root "$OUT"
# The checks for the simulator (check/app).
"$JAVA_HOME/bin/jar" --create --file "$OUT/check.jar" -C "$OUT/classes" .
