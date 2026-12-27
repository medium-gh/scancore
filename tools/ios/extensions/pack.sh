#!/usr/bin/env bash
# SCANCORE with what runs its extensions:
# pack.sh <unsigned IPA> <folder of assemble.sh> <new IPA>
set -euo pipefail
mkdir -p "$(dirname "$3")" && OUT=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
WORK=$(mktemp -d)
unzip -q "$1" -d "$WORK"
APP=$WORK/Payload/SCANCORE.app
[ ! -e "$APP/ExtensionHost" ] || { echo "The app has a folder ExtensionHost of its own now, look at pack.sh" >&2; exit 1; }
mkdir -p "$APP/Frameworks"
cp -R "$2/Frameworks/." "$APP/Frameworks/"
cp -R "$2/ExtensionHost" "$APP/"
python3 - "$APP" <<'PY'
import pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1])
own = plistlib.loads((app / "Info.plist").read_bytes())
def number(text): return ([int(part) for part in text.split(".")] + [0, 0])[:3]  # 17 is 17.0
for name in ["ExtensionRunner", "Java", "QuickJS", "SQLite"]:
    info = plistlib.loads((app / f"Frameworks/{name}.framework/Info.plist").read_bytes())
    # A framework that asks for a newer system than the app would only fail there.
    if number(info["MinimumOSVersion"]) > number(own["MinimumOSVersion"]):
        sys.exit(f"{name} needs iOS {info['MinimumOSVersion']}, the app {own['MinimumOSVersion']}")
for needed in ["Frameworks/Java.framework/Java", "Frameworks/Java.framework/lib/lib/modules", "ExtensionHost/jars/0-ios.jar", "ExtensionHost/cloudstream", "ExtensionHost/echo"]:
    if not (app / needed).exists():
        sys.exit(f"the app has no {needed}")
# Sideloading tools sign an app like any other as long as it is one process.
for folder in ["Extensions", "PlugIns"]:
    if (app / folder).exists():
        sys.exit(f"the app has a folder {folder}")
print(own["CFBundleIdentifier"], own["CFBundleShortVersionString"], "iOS", own["MinimumOSVersion"])
PY
rm -f "$OUT"
(cd "$WORK" && zip -qry9 "$OUT" Payload)
rm -rf "$WORK"
ls -lh "$OUT"
