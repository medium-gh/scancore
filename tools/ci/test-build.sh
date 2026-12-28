#!/usr/bin/env bash
# tools/ci/test-build.sh <commit>: the finished builds of a commit, as
# "<release.yml's run> <macos.yml's run> <ios.yml's run>". Prints nothing
# without a complete test build of Windows, Linux and Android on pre-release;
# a "-" stands for a Mac or iPhone package that is not there (yet). With
# "any" as a second word the first may be one too.
# Needs GH_TOKEN and GITHUB_REPOSITORY.
set -euo pipefail
sha=$1 any=${2:-}

# passed <workflow> <package>...: the newest run of that workflow that has them all.
# (release.yml run by hand builds the tag it is given, not the commit it stands at.)
passed() {
  local workflow=$1 runs run have name all
  shift
  runs=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs?status=success&head_sha=$sha&per_page=20" \
           -q ".workflow_runs[] | select(.event == \"push\" or (.event == \"workflow_dispatch\" and \"$workflow\" != \"release.yml\")) | .id") || { echo "could not ask GitHub about $workflow" >&2; return 0; }
  for run in $runs; do
    have=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/artifacts?per_page=100" -q '[.artifacts[] | select(.expired | not) | .name] | join(" ")') || { echo "could not ask GitHub about run $run" >&2; return 0; }
    all=1
    for name in "$@"; do
      case " $have " in
        *" $name "*) ;;
        *) echo "$workflow run $run has no $name" >&2; all=; break ;;
      esac
    done
    [ -z "$all" ] || { echo "$run"; return 0; }
  done
  echo "$sha has no finished $workflow run with $*" >&2
}

release=$(passed release.yml scancore-Windows scancore-Windows-ARM64 scancore-AppImage scancore-Android scancore-Android-armv7 scancore-Flatpak)
[ -n "$release$any" ] || exit 0
mac=$(passed macos.yml scancore-macOS)
ios=$(passed ios.yml scancore-iOS)
echo "${release:--} ${mac:--} ${ios:--}"
