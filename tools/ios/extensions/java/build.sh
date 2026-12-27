#!/usr/bin/env bash
# Compiles Java for the iPhone, on a Mac: build.sh <simulator|device> <new folder>.
# Only the interpreter ("zero"), since an iPhone allows no code made at run
# time, and as static libraries, since there Java is one library in one
# framework. Needs autoconf and a JDK to start from (JAVA_HOME).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/source.sh"
TARGET=$1
mkdir -p "$2" && OUT=$(cd "$2" && pwd)
WORK=${WORK:-$PWD/java-work}
mkdir -p "$WORK" && cd "$WORK"
case $TARGET in
  simulator) SDK=iphonesimulator TRIPLE=arm64-apple-ios26.0-simulator ;;
  device) SDK=iphoneos TRIPLE=arm64-apple-ios26.0 ;;
esac
SDK_PATH=$(xcrun --sdk "$SDK" --show-sdk-path)
JOBS=$(sysctl -n hw.ncpu)

[ -d mobile/make ] || get_java mobile
cd mobile
# Java finds its own functions by looking through the program that runs. Here
# it is a library in a framework, so it has to look through everything loaded.
perl -pi -e 's/dlopen\((nullptr|NULL), RTLD_FIRST\)/dlopen($1, RTLD_LAZY)/' src/hotspot/os/posix/os_posix.cpp src/java.base/unix/native/libjava/jni_util_md.c
# The interpreter runs no code it made itself, yet asks for memory that may
# hold some, which an iPhone refuses.
perl -pi -e 's/PROT_READ\|PROT_WRITE\|PROT_EXEC/PROT_READ|PROT_WRITE/' src/hotspot/os/bsd/os_bsd.cpp
# The switch between writing and running such memory, which the interpreter's
# part of the source lacks on Apple's processors: there is nothing to switch.
perl -0pi -e 's/(?=void os::setup_fpu\(\) \{\})/#if defined(AARCH64) && defined(__APPLE__)\nWXMode DefaultWXWriteMode = WXWrite;\nTHREAD_LOCAL bool os::_jit_exec_enabled = false;\nvoid os::thread_wx_enable_write_impl() {}\n#endif\n\n/' src/hotspot/os_cpu/bsd_zero/os_bsd_zero.cpp
git diff --stat
[ "$(git diff --name-only | wc -l)" -eq 4 ] || { echo "Java's source has changed, look at build.sh" >&2; exit 1; }
cd ..

if [ ! -f ffi/lib/libffi.a ]; then
  curl -fsSLo libffi.tar.gz "https://github.com/libffi/libffi/releases/download/v$FFI_VERSION/libffi-$FFI_VERSION.tar.gz"
  echo "$FFI_SHA256  libffi.tar.gz" | shasum -a 256 -c -
  tar xf libffi.tar.gz
  (
    cd "libffi-$FFI_VERSION"
    # A build machine of another kind, so that configure does not try to run
    # what it compiles for the phone.
    ./configure --build=x86_64-apple-darwin --host=aarch64-apple-darwin --prefix="$WORK/ffi" --libdir="$WORK/ffi/lib" \
      --disable-shared --enable-static --disable-docs --disable-multi-os-directory \
      CC="xcrun --sdk $SDK clang -target $TRIPLE -isysroot $SDK_PATH" > ../ffi.log 2>&1
    make -j"$JOBS" >> ../ffi.log 2>&1
    make install >> ../ffi.log 2>&1
  ) || { tail -40 ffi.log; exit 1; }
fi

cd mobile
FLAGS="-target $TRIPLE -isysroot $SDK_PATH"
CCACHE=(--disable-precompiled-headers)
if command -v ccache > /dev/null; then CCACHE+=(--enable-ccache); fi
bash configure --with-conf-name=phone --openjdk-target=aarch64-macos-ios --with-jvm-variants=zero \
  --with-boot-jdk="$JAVA_HOME" --with-version-string="$JAVA_VERSION" --with-native-debug-symbols=none --disable-warnings-as-errors \
  --with-sysroot="$SDK_PATH" --with-extra-cflags="$FLAGS" --with-extra-cxxflags="$FLAGS" --with-extra-ldflags="$FLAGS" \
  --with-libffi-include="$WORK/ffi/include" --with-libffi-lib="$WORK/ffi/lib" \
  --with-cups-include="$(xcrun --sdk macosx --show-sdk-path)/usr/include" --with-jobs="$JOBS" "${CCACHE[@]}" || {
  tail -60 build/phone/config.log 2> /dev/null
  exit 1
}
MODULES=()
for M in $JAVA_MODULES; do MODULES+=("$M-java"); done
make -k CONF=phone "${MODULES[@]}" java.base-gendata java.base-copy java.logging-copy java.xml-copy hotspot-zero-static-libs java.base-static-libs

# Only what is needed later: the libraries, the classes and Java's settings.
mkdir -p "$OUT/static" "$OUT/modules" "$OUT/conf" "$OUT/libs" "$OUT/legal"
cp LICENSE ADDITIONAL_LICENSE_INFO ASSEMBLY_EXCEPTION "$OUT/legal/"
cp "../libffi-$FFI_VERSION/LICENSE" "$OUT/legal/libffi-LICENSE"
find build/phone/support/native/java.base build/phone/hotspot -name '*.a' -path '*static*' -exec cp {} "$OUT/static/" \;
cp ../ffi/lib/libffi.a "$OUT/static/"
for M in $JAVA_MODULES; do
  cp -R "build/phone/jdk/modules/$M" "$OUT/modules/"
  for KIND in conf libs; do
    if [ -d "build/phone/support/modules_$KIND/$M" ]; then cp -R "build/phone/support/modules_$KIND/$M" "$OUT/$KIND/"; fi
  done
done
# Left by make for itself, and libraries that are in "static" already.
find "$OUT/modules" "$OUT/conf" "$OUT/libs" \( -name '_the.*' -o -name '_*.marker*' -o -name '*.a' -o -name '*.dylib' \) -delete
ls -l "$OUT/static"
du -sh "$OUT"/*
