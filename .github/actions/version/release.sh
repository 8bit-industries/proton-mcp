#!/usr/bin/env bash
# version: the 'Release or not' step of action.yml.
#
# Says whether the version is one to release: no prerelease, not 0.0.0,
# and no tag of it yet. Writes tag and release to the step's outputs.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
version=${VERSION:?}             # GitVersion's SemVer
github_output=${GITHUB_OUTPUT:?} # file the step's outputs are appended to

# ── release ─────────────────────────────────────────────────────────────────
# Its tag, and whether to release it, with the reason in the log.
tag="v$version"
release=false
if [[ $version == *-* ]]; then
  echo "$version: a prerelease, not released."
elif [[ $version == 0.0.0 ]]; then
  echo "$version: nothing to release yet."
elif git rev-parse -q --verify "refs/tags/$tag" > /dev/null; then
  echo "$version: $tag exists already."
else
  echo "$version: to release as $tag."
  release=true
fi

# ── output ──────────────────────────────────────────────────────────────────
# The tag and the verdict, as the step's outputs.
{
  echo "tag=$tag"
  echo "release=$release"
} >> "$github_output"
