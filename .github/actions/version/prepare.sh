#!/usr/bin/env bash
# version: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, with
# the configuration the version is worked out with. The action has no
# inputs.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}          # this action's directory
github_output=${GITHUB_OUTPUT:?}             # file the step's outputs are appended to
gitversion_version=${GITVERSION_VERSION:?}   # pinned GitVersion release
gitversion_sha256=${GITVERSION_SHA256:?}     # sha256 of its release asset

# ── helpers ─────────────────────────────────────────────────────────────────
# box and info, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── history ─────────────────────────────────────────────────────────────────
# A version is worked out from the history and the tags: a shallow checkout
# has neither, and would give a wrong version rather than none. Stops here,
# before a download.
if [ "$(git rev-parse --is-shallow-repository 2> /dev/null)" != false ]; then
  echo "::error::The checkout is shallow or not a git repository: check out with fetch-depth: 0, so the history and the tags are there."
  exit 1
fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the configuration, and a blank line.
box "👾 8bit industries" "$(emoji "🔖") VERSION CALCULATOR" "gitversion ${gitversion_version} · $(git rev-parse --short HEAD)"
info config "$(mark_config version-calculator.yaml)"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, and for the report the tool
# and when the version was started.
{
  echo "version=${gitversion_version}"
  echo "sha256=${gitversion_sha256}"
  echo "tool=gitversion ${gitversion_version}"
  echo "started-at=$(date +%s)"
} >> "$github_output"
