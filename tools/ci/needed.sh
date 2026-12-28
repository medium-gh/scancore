#!/usr/bin/env bash
# tools/ci/needed.sh <workflow file>: whether this run has to build. A tag's
# has not when the same commit's test build on pre-release has passed or is
# still running: Macs are few, and nothing is built on them twice.
# Prints needed=true or needed=false. Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
if [ "${GITHUB_EVENT_NAME:-}" = push ] && [ "${GITHUB_REF_TYPE:-}" = tag ]; then
  SHA=$(git rev-parse HEAD)
  RUN=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$1/runs?branch=pre-release&event=push&head_sha=$SHA" \
          -q '[.workflow_runs[] | select(.status != "completed" or .conclusion == "success")][0].id // empty')
  if [ -n "$RUN" ]; then
    echo "$SHA is run $RUN's: not building it again." >&2
    echo "needed=false"
    exit 0
  fi
fi
echo "needed=true"
