#!/usr/bin/env bash
# The framework that runs Java in the app, and for the simulator the app that
# checks it: runner.sh <simulator|device> <out>. Needs a JDK (jni.h).
set -euo pipefail
TARGET=$1
mkdir -p "$2" && OUT=$(cd "$2" && pwd)
cd "$(dirname "$0")"
. ./target.sh
xcrun --sdk "$SDK" clang -target "$TRIPLE" -isysroot "$SDK_PATH" -c -O2 -std=gnu11 -fobjc-arc -Wall -Wextra -Wno-unused-parameter -Werror \
  Runner/Pages.m -o "$OUT/Pages.o"
xcrun --sdk "$SDK" clang -target "$TRIPLE" -isysroot "$SDK_PATH" -dynamiclib -O2 -std=gnu11 -Wall -Wextra -Werror \
  -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" -install_name @rpath/ExtensionRunner.framework/ExtensionRunner \
  -exported_symbols_list Runner/exported.txt Runner/Run.c Runner/Pictures.c "$OUT/Pages.o" \
  -framework Foundation -framework UIKit -framework WebKit -framework CoreFoundation -framework CoreGraphics -framework CoreText -framework ImageIO -o "$OUT/ExtensionRunner"
rm "$OUT/Pages.o"
nm -gU "$OUT/ExtensionRunner"
[ "$TARGET" = device ] && exit 0
rm -rf "$OUT/Check.app" && mkdir -p "$OUT/Check.app"
xcrun --sdk "$SDK" swiftc -target "$TRIPLE" -sdk "$SDK_PATH" -O -swift-version 5 -parse-as-library -module-name Check check/app/*.swift -o "$OUT/Check.app/Check"
plist Check APPL > "$OUT/Check.app/Info.plist"
