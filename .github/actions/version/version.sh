#!/usr/bin/env bash
# version: the 'Version' step of action.yml.
#
# Works out the version of the checkout's HEAD with GitVersion and the
# repository's .github/configs/version-calculator.yaml, or the org default
# beside these actions, and whether it is one to release. Prints only
# GitVersion's own output: the version is for the outputs and the Report
# step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables. GitVersion reads
# GITHUB_REF itself, for the branch of a detached checkout.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
# Where the binary was installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own .github/configs/version-calculator.yaml or, without
# one, the shared default.
config=.github/configs/version-calculator.yaml
if [ ! -f "$config" ]; then config="$action_path/../../configs/version-calculator.yaml"; fi
echo "Config: $config"

# ── version ─────────────────────────────────────────────────────────────────
# The JSON of every variable, kept for the outputs. No fetch: the checkout
# has the history and the tags, and its token is not kept for one. No
# cache, which would land in the checkout. No telemetry.
json="$runner_temp/version.json"
status=0
tool_start "gitversion"
"$install_dir/gitversion" --telemetry-opt-out --no-fetch --no-cache --config "$config" --output json \
  > "$json" || status=$?
cat "$json"
tool_end
if [ "$status" -ne 0 ]; then exit "$status"; fi
version=$(jq -r '.SemVer // empty' "$json")
if [ -z "$version" ]; then
  echo "::error::GitVersion gave no SemVer."
  exit 1
fi
tag="v${version}"

# ── release ─────────────────────────────────────────────────────────────────
# A version to release has no prerelease label (a commit of the main
# branch), no tag yet, and is not 0.0.0, which is what a history without a
# release-worthy commit gives.
release=false
why=""
if [[ "$version" == *-* ]]; then
  why="a prerelease"
elif [ "$version" = 0.0.0 ]; then
  why="nothing to release yet"
elif git rev-parse -q --verify "refs/tags/${tag}" > /dev/null; then
  why="${tag} exists"
else
  release=true
fi

# ── outputs ─────────────────────────────────────────────────────────────────
# For the job's outputs and the Report step.
{
  echo "version=${version}"
  echo "tag=${tag}"
  echo "release=${release}"
  if [ "$release" = true ]; then
    echo "result=${version} · to release as ${tag}"
  else
    echo "result=${version} · no release: ${why}"
  fi
} >> "$github_output"
