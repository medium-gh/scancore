#!/usr/bin/env bash
# What each part adds to the package, zipped as an IPA is: sizes.sh <folder of assemble.sh>
set -euo pipefail
zipped() { local FILE; FILE=$(mktemp -u).zip; (cd "$(dirname "$1")" && zip -qr9 "$FILE" "$(basename "$1")"); wc -c < "$FILE"; rm -f "$FILE"; }
line() { printf 'SIZE %-28s %7.1f MB on disk %7.1f MB zipped\n' "$1" "$(echo "$(du -sk "$2" | cut -f1) / 1024" | bc -l)" "$(echo "$(zipped "$2") / 1048576" | bc -l)"; }
line "Java library" "$1/Frameworks/Java.framework/Java"
line "Java home (modules)" "$1/Frameworks/Java.framework/lib"
line "JavaScript engine" "$1/Frameworks/QuickJS.framework"
line "database" "$1/Frameworks/SQLite.framework"
line "host" "$1/ExtensionHost"
line "everything" "$1"
