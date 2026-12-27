# Which Java the app has: OpenJDK's own project for phones, at one commit.
# Sourced by the other scripts, so that the Java that packs the modules
# (tools.sh) and the one on the phone (build.sh) are of the same source and
# name, which jlink insists on.
JAVA_REVISION=c13417aa36f8f44755d0984b58aa735d0b41f233
JAVA_VERSION=28-scancore
# (Not visible to jdeps but needed: letters and dates of other languages.)
JAVA_MODULES="java.base java.logging java.sql java.transaction.xa java.xml jdk.charsets jdk.localedata jdk.unsupported jdk.zipfs"
FFI_VERSION=3.8.3
FFI_SHA256=ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2

get_java() { # <folder>
  git init -q "$1"
  git -C "$1" fetch -q --depth 1 https://github.com/openjdk/mobile "$JAVA_REVISION"
  git -C "$1" checkout -q FETCH_HEAD
}
