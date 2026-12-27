#!/usr/bin/env bash
# The host's test extensions in one folder, each with the key it is signed
# with: extensions.sh <host/testext/build> <new folder>
set -euo pipefail
mkdir -p "$2"
cp "$1"/apk/testext.{apk,jar} "$1/animeapk/testanime.apk" "$1/cs3/testcs.cs3" "$1/eapk/testecho.eapk" "$2/"
cp "$1/apk/signer.txt" "$2/testext.signer"
cp "$1/animeapk/signer.txt" "$2/testanime.signer"
cp "$(dirname "$0")/calls.json" "$2/"
