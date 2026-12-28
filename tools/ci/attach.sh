#!/usr/bin/env bash
# tools/ci/attach.sh <tag>: puts the Mac and iPhone packages of a release's
# commit on its page, as soon as each is there. The release does not wait for
# them (GitHub's Macs can be taken for half an hour). Can run any number of
# times: what is on the page already stays.
# Needs GH_TOKEN, GITHUB_REPOSITORY and RELEASE_SIGNING_KEY.
set -euo pipefail
TAG=$1 VERSION=${1#v} R=$GITHUB_REPOSITORY
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

gh release view "$TAG" --repo "$R" --json assets,body > "$WORK/page.json" 2> /dev/null || { echo "$TAG is not published yet: nothing to add to."; exit 0; }
SHA=$(gh api "repos/$R/commits/$TAG" -q .sha)
FOUND=$(bash "$HERE/test-build.sh" "$SHA" any)
read -r _ MAC IOS <<< "$FOUND"

on_page() { jq -e --arg n "$1" '.assets[] | select(.name == $n)' "$WORK/page.json" > /dev/null; }

# attach <run> <artifact> <file>: signed as every package is (<file>.sig,
# Ed25519, base64), or the app's updater would not take it.
attach() {
  local run=$1 file=$3
  if on_page "$file" && on_page "$file.sig"; then echo "$file is there."; return 0; fi
  [ "$run" != - ] || { echo "$file is not built yet."; return 0; }
  [ -n "${RELEASE_SIGNING_KEY:-}" ] || { echo "::error::The RELEASE_SIGNING_KEY secret is not set."; exit 1; }
  gh run download "$run" --repo "$R" --name "$2" --dir "$WORK/$2"
  [ -f "$WORK/$2/$file" ] || { echo "::error::Run $run has no $file in $2."; exit 1; }
  (umask 077; printf '%s\n' "$RELEASE_SIGNING_KEY" > "$WORK/signing.pem")
  openssl pkeyutl -sign -inkey "$WORK/signing.pem" -rawin -in "$WORK/$2/$file" | base64 -w0 > "$WORK/$2/$file.sig"
  rm -f "$WORK/signing.pem"
  # The signature first: a package without one is refused.
  gh release upload "$TAG" "$WORK/$2/$file.sig" --repo "$R" --clobber
  gh release upload "$TAG" "$WORK/$2/$file" --repo "$R" --clobber
  echo "Added $file from run $run."
}
DMG="SCANCORE-$VERSION-macos-universal.dmg" IPA="SCANCORE-$VERSION-ios-unsigned.ipa"
attach "$MAC" scancore-macOS "$DMG"
attach "$IOS" scancore-iOS "$IPA"

# Their lines on the page say "follows" until then (release.yml).
gh release view "$TAG" --repo "$R" --json assets,body > "$WORK/page.json"
jq -r .body "$WORK/page.json" | tr -d '\r' > "$WORK/notes.md"; cp "$WORK/notes.md" "$WORK/before.md"
if on_page "$DMG"; then sed -i 's/^| macOS 13+ |.*/| macOS 13+ | `macos-universal.dmg` |/' "$WORK/notes.md"; fi
if on_page "$IPA"; then sed -i 's/^| iPhone and iPad (beta) |.*/| iPhone and iPad (beta) | `ios-unsigned.ipa`: sign and install it with AltStore, SideStore or Sideloadly |/' "$WORK/notes.md"; fi
cmp -s "$WORK/notes.md" "$WORK/before.md" || gh release edit "$TAG" --repo "$R" --notes-file "$WORK/notes.md"

# AUR, Homebrew and winget manifests with this release's checksums, ready to
# submit (packaging/update-manifests.py): they need the Mac's. Pre-releases
# have none.
if on_page "$DMG" && [[ $TAG != *-* ]] && ! on_page "SCANCORE-$VERSION-package-manifests.zip"; then
  python3 "$HERE/../../packaging/update-manifests.py" "$VERSION" --out "$WORK/manifests"
  (cd "$WORK/manifests" && zip -qr "$WORK/SCANCORE-$VERSION-package-manifests.zip" .)
  gh release upload "$TAG" "$WORK/SCANCORE-$VERSION-package-manifests.zip" --repo "$R" --clobber
fi
