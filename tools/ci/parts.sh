#!/usr/bin/env bash
# Parts that take long to build and seldom change, kept as files of the
# pre-release "build-parts" (GitHub's cache holds 10 GB and forgets them, and
# a tag cannot read what a branch put there). A part's name ends with a hash
# of all it is made from, so a change makes a new one by itself.
#
# parts.sh key <path>...        : that hash, for the files as committed
# parts.sh has <file>           : is it there?
# parts.sh get <file> <folder>  : fetched into the folder (fails when it is not there)
# parts.sh put <file>...        : kept from now on
# Needs GH_TOKEN and GITHUB_REPOSITORY (all but key).
set -euo pipefail
TAG=build-parts
CMD=$1; shift
case $CMD in
key)
  # A path that is not there must not go unseen.
  for path in "$@"; do git ls-files --error-unmatch -- "$path" > /dev/null; done
  git ls-files -s -- "$@" | git hash-object --stdin | cut -c1-16 ;;
has)
  gh release view "$TAG" --repo "$GITHUB_REPOSITORY" --json assets -q '.assets[] | select(.state == "uploaded") | .name' 2> /dev/null | grep -qxF "$1" ;;
get)
  bash "$0" has "$1" || exit 1
  mkdir -p "$2"
  gh release download "$TAG" --repo "$GITHUB_REPOSITORY" --pattern "$1" --dir "$2" --clobber ;;
put)
  if ! gh release view "$TAG" --repo "$GITHUB_REPOSITORY" > /dev/null 2>&1; then
    gh release create "$TAG" --repo "$GITHUB_REPOSITORY" --prerelease --latest=false --target "${GITHUB_SHA:-main}" --title "Build parts" \
      --notes "Finished parts for SCANCORE's own builds (tools/ci/parts.sh). Nothing to install here." ||
      gh release view "$TAG" --repo "$GITHUB_REPOSITORY" > /dev/null # (Another job was first.)
  fi
  for file in "$@"; do
    # The first one stays: what was checked is what is used.
    bash "$0" has "$(basename "$file")" || gh release upload "$TAG" "$file" --repo "$GITHUB_REPOSITORY" || bash "$0" has "$(basename "$file")"
  done ;;
*) echo "parts.sh key|has|get|put" >&2; exit 2 ;;
esac
