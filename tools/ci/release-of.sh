#!/usr/bin/env bash
# tools/ci/release-of.sh <commit>: the tag of its published release (of the
# newest 20), or nothing. Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
for tag in $(gh release list --repo "$GITHUB_REPOSITORY" --limit 20 --json tagName,isDraft -q '.[] | select(.isDraft | not) | .tagName | select(test("^v[0-9]"))'); do
  if [ "$(gh api "repos/$GITHUB_REPOSITORY/commits/$tag" -q .sha)" = "$1" ]; then echo "$tag"; exit 0; fi
done
