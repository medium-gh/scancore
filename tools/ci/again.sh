#!/usr/bin/env bash
# tools/ci/again.sh <run>: starts a run again whose jobs only never got a Mac
# (GitHub gives up on a job after 15 minutes without one). Anything that
# really failed is left as it is. A Mac or iPhone build that a newer push
# cancelled is started for the release that still needs it.
# Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
RUN=$1 R=$GITHUB_REPOSITORY
read -r CONCLUSION ATTEMPT SHA FILE <<< "$(gh api "repos/$R/actions/runs/$RUN" -q '"\(.conclusion) \(.run_attempt) \(.head_sha) \(.path | split("/") | last | split("@")[0])"')"
BAD=$(gh api "repos/$R/actions/runs/$RUN/jobs?per_page=100" -q '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out") | .id')
NO_MAC=
for job in $BAD; do
  if gh api "repos/$R/check-runs/$job/annotations" -q '.[].message' | grep -q "not acquired by Runner"; then NO_MAC=1; else NO_MAC=; break; fi
done
if [ -n "$NO_MAC" ]; then
  [ "$ATTEMPT" -lt 12 ] || { echo "::error::No Mac for run $RUN in $ATTEMPT tries."; exit 1; }
  echo "Run $RUN got no Mac: once more (try $((ATTEMPT + 1)))."
  gh run rerun "$RUN" --repo "$R" --failed
elif [ "$CONCLUSION" = cancelled ] && [[ $FILE = macos.yml || $FILE = ios.yml ]]; then
  TAG=$(bash "$(dirname "$0")/release-of.sh" "$SHA")
  [ -n "$TAG" ] || { echo "Cancelled, and no release needs it."; exit 0; }
  read -r _ MAC IOS <<< "$(bash "$(dirname "$0")/test-build.sh" "$SHA" any)"
  [ "$FILE" = macos.yml ] && HAVE=$MAC || HAVE=$IOS
  [ "$HAVE" = - ] || { echo "$TAG has another run's."; exit 0; }
  echo "$TAG still needs it: $FILE for that tag."
  gh workflow run "$FILE" --repo "$R" --ref "$TAG"
else
  echo "Run $RUN: $CONCLUSION, not for want of a Mac."
fi
