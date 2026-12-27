#!/usr/bin/env bash
# The database some extensions keep things in, for the phone:
# sqlite.sh <simulator|device> <out file>. The library that belongs to the
# host's sqlite-jdbc (its version is in host/gradle/libs.versions.toml), put
# together as that project's Makefile does it.
set -euo pipefail
TARGET=$1 OUT=$2 HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/target.sh"
VERSION=$(sed -nE 's/^sqlite-jdbc = "org.xerial:sqlite-jdbc:([0-9.]+)"\r?$/\1/p' "$HERE/../../../host/gradle/libs.versions.toml")
mkdir -p "$(dirname "$OUT")"
OUT=$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")
WORK=$(mktemp -d)
git clone -q --depth 1 --branch "$VERSION" https://github.com/xerial/sqlite-jdbc "$WORK/jdbc"
cd "$WORK/jdbc"
curl -fsSLo slf4j.jar https://repo1.maven.org/maven2/org/slf4j/slf4j-api/1.7.36/slf4j-api-1.7.36.jar
mkdir -p built
"$JAVA_HOME/bin/javac" -nowarn -proc:none -cp slf4j.jar -d built/classes -sourcepath src/main/java -h built src/main/java/org/sqlite/core/NativeDB.java
mv built/org_sqlite_core_NativeDB.h built/NativeDB.h
# SQLite itself in one file, from the version's parts: 3.53.4 is 3530400.
IFS=. read -r A B C _ <<< "$VERSION.0.0"
NUMBER=$(printf '%d%02d%02d00' "$A" "$B" "$C")
for YEAR in 2026 2027 2025; do curl -fsSLo sqlite.zip "https://www.sqlite.org/$YEAR/sqlite-amalgamation-$NUMBER.zip" && break; done
unzip -q sqlite.zip
SOURCE=sqlite-amalgamation-$NUMBER
perl -pe 's/sqlite3_api;/sqlite3_api = 0;/g' "$SOURCE/sqlite3ext.h" > built/sqlite3ext.h
perl -pe 's/^opendb_out:/  if(!db->mallocFailed && rc==SQLITE_OK){ rc = RegisterExtensionFunctions(db); }\nopendb_out:/' "$SOURCE/sqlite3.c" > built/sqlite3.c
grep -q RegisterExtensionFunctions built/sqlite3.c
# (Named before it is used: C has asked for that since 1999, and Xcode's compiler does.)
printf 'struct sqlite3;\nint RegisterExtensionFunctions(struct sqlite3 *);\n' | cat - built/sqlite3.c src/main/ext/*.c > built/all.c
FLAGS=()
# Its own options, as they stand in the Makefile.
while read -r FLAG; do FLAGS+=("$FLAG"); done < <(grep -oE '^[[:space:]]+-D[A-Z0-9_]+(=[0-9]+)?' Makefile | tr -d '[:blank:]' | sort -u)
[ "${#FLAGS[@]}" -gt 15 ] || { echo "sqlite-jdbc's Makefile has changed, look at sqlite.sh" >&2; exit 1; }
xcrun --sdk "$SDK" clang -target "$TRIPLE" -isysroot "$SDK_PATH" -dynamiclib -O2 -w -std=gnu11 "${FLAGS[@]}" -DSQLITE_ENABLE_LOCKING_STYLE=0 \
  -Ibuilt -I"$SOURCE" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  -install_name @rpath/SQLite.framework/SQLite built/all.c src/main/java/org/sqlite/core/NativeDB.c -o "$OUT"
strip -x "$OUT"
echo "$(nm -gU "$OUT" | grep -c ' _Java_') functions for Java, $(wc -c < "$OUT") bytes"
rm -rf "$WORK"
