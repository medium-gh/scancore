#!/usr/bin/env bash
# The iOS home screen icons, drawn from the logo: tools/ios/icons.sh [out]
# (default build/ios-icons, where src/CMakeLists.txt looks). Needs
# rsvg-convert (brew install librsvg). iOS rounds the corners itself, so
# they are drawn from the square pictures (tools/icons/app-icons.mjs).
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-build/ios-icons}"
mkdir -p "$out"
draw() { rsvg-convert -w "$1" -h "$1" "$2" -o "$out/$3"; }
for file in resources/branding/icons/*.svg; do
  key="$(basename "$file" .svg)"
  name="AppIcon-$key"
  # The one it is installed with; Info.plist names the others.
  [ "$key" = black ] && name=AppIcon
  draw 120 "$file" "${name}60x60@2x.png"
  draw 180 "$file" "${name}60x60@3x.png"
  draw 152 "$file" "${name}76x76@2x~ipad.png"
  draw 167 "$file" "${name}83.5x83.5@2x~ipad.png"
done
ls -l "$out"
