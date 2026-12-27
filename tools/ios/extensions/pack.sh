#!/usr/bin/env bash
# SCANCORE with its extension helper:
# pack.sh <unsigned IPA> <folder with ios-extension-helper's parts> <new IPA>
set -euo pipefail
mkdir -p "$(dirname "$3")" && OUT=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
WORK=$(mktemp -d)
unzip -q "$1" -d "$WORK"
APP=$WORK/Payload/SCANCORE.app
[ ! -e "$APP/Extensions" ] || { echo "The app has a folder Extensions of its own now, look at pack.sh" >&2; exit 1; }
mkdir -p "$APP/Frameworks"
cp -R "$2/ExtensionLink.framework" "$APP/Frameworks/"
cp -R "$2/Extensions" "$APP/"
python3 - "$APP" <<'PY'
import pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1])
own = plistlib.loads((app / "Info.plist").read_bytes())
name = own["CFBundleIdentifier"]
helper = app / "Extensions/ExtensionHelper.appex"
# iOS wants the same version in both, and ids that start with the app's.
for part in [helper / "Info.plist", app / "Frameworks/ExtensionLink.framework/Info.plist"]:
    info = plistlib.loads(part.read_bytes())
    if not info["CFBundleIdentifier"].startswith(name + "."):
        sys.exit(f"{part}: {info['CFBundleIdentifier']} does not belong to {name}")
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        info[key] = own[key]
    part.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
# The point the helper offers itself for and the app's own word on it.
point = plistlib.loads((helper / "Info.plist").read_bytes())["EXAppExtensionAttributes"]["EXExtensionPointIdentifier"]
said = [key for file in (app / "Extensions").glob("*.appexpt") for key in plistlib.loads(file.read_bytes())]
if point != name + ".java-helper" or point not in said:
    sys.exit(f"the extension point is {point}, the app has {said}")
for needed in ["Frameworks/Java.framework/Java", "Frameworks/Java.framework/lib/lib/modules", "Frameworks/QuickJS.framework/QuickJS", "host/jars/0-ios.jar", "host/cloudstream", "host/echo"]:
    if not (helper / needed).exists():
        sys.exit(f"the helper has no {needed}")
print(point, own["CFBundleShortVersionString"])
PY
rm -f "$OUT"
(cd "$WORK" && zip -qry9 "$OUT" Payload)
rm -rf "$WORK"
ls -lh "$OUT"
