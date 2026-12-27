# Sourced: what to compile for, "simulator" or "device" in TARGET.
# The oldest system is the app's own (Qt's, see CMAKE_OSX_DEPLOYMENT_TARGET).
IOS=17.0
case ${TARGET:?} in
  simulator) SDK=iphonesimulator TRIPLE=arm64-apple-ios$IOS-simulator PLATFORM=iPhoneSimulator ;;
  device) SDK=iphoneos TRIPLE=arm64-apple-ios$IOS PLATFORM=iPhoneOS ;;
  *) echo "simulator or device, not $TARGET" >&2; exit 1 ;;
esac
SDK_PATH=$(xcrun --sdk "$SDK" --show-sdk-path)

framework() { # <name> <library> <folder>: the library as a framework there
  mkdir -p "$3/$1.framework"
  cp "$2" "$3/$1.framework/$1"
  plist "$1" FMWK > "$3/$1.framework/Info.plist"
}

plist() { # <name> <FMWK|APPL>
  cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$1</string>
<key>CFBundleIdentifier</key><string>com.mediumdev.scancore.$1</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>$1</string>
<key>CFBundlePackageType</key><string>$2</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>$PLATFORM</string></array>
<key>MinimumOSVersion</key><string>$IOS</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsInWebContent</key><true/></dict>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
</dict></plist>
PLIST
}
