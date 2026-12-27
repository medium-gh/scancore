#!/usr/bin/env bash
# What each part adds to the package, zipped as an IPA is: sizes.sh <assembled app>
set -euo pipefail
zipped() { local FILE; FILE=$(mktemp -u).zip; (cd "$(dirname "$1")" && zip -qr9 "$FILE" "$(basename "$1")"); wc -c < "$FILE"; rm -f "$FILE"; }
line() { printf 'SIZE %-28s %7.1f MB on disk %7.1f MB zipped\n' "$1" "$(echo "$(du -sk "$2" | cut -f1) / 1024" | bc -l)" "$(echo "$(zipped "$2") / 1048576" | bc -l)"; }
HELPER=$1/Extensions/ExtensionHelper.appex
line "Java library" "$HELPER/Frameworks/Java.framework/Java"
line "Java home (modules)" "$HELPER/Frameworks/Java.framework/lib"
line "JavaScript engine" "$HELPER/Frameworks/QuickJS.framework"
line "host" "$HELPER/host"
line "everything" "$1"
