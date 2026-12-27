#!/usr/bin/env bash
# tools/ci/test-build.sh <commit>: the complete test build of a commit on
# pre-release, as "<release.yml's run id> <macos.yml's run id>". Prints
# nothing when one of the two did not pass or a package is missing.
# Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
sha=$1

# passed <workflow> <package>...: the run of that workflow that has them all.
passed() {
  local workflow=$1 run have name
  shift
  run=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?branch=pre-release&event=push&status=success&head_sha=$sha" \
          -q '.workflow_runs[0].id // empty') || { echo "could not ask GitHub about $workflow" >&2; return 0; }
  [ -n "$run" ] || { echo "$sha has no passed $workflow run on pre-release" >&2; return 0; }
  have=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts?per_page=100" -q '[.artifacts[] | select(.expired | not) | .name] | join(" ")') || { echo "could not ask GitHub about run $run" >&2; return 0; }
  for name in "$@"; do
    case " $have " in
      *" $name "*) ;;
      *) echo "$workflow run $run has no $name" >&2; return 0 ;;
    esac
  done
  echo "$run"
}

release=$(passed release.yml scancore-Windows scancore-Windows-ARM64 scancore-AppImage scancore-Android scancore-Android-armv7 scancore-Flatpak)
mac=$(passed macos.yml scancore-macOS)
if [ -n "$release" ] && [ -n "$mac" ]; then echo "$release $mac"; fi
