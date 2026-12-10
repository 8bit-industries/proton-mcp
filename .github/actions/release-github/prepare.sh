#!/usr/bin/env bash
# release-github: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the release was called with. Of the token it is told only
# whose it is, never the token.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
artifact_name=${ARTIFACT_NAME-}      # input `artifact-name`; may be empty
directory=${DIRECTORY?}              # input `directory`
tag=${TAG?}                          # input `tag`
title=${RELEASE_TITLE-}              # input `title`; the tag when empty
prerelease=${PRERELEASE-}            # input `prerelease`: 'true' or 'false'
token_given=${TOKEN_GIVEN:?}         # input `token`, never its value: default (the job's own), given or none

# ── defaults ────────────────────────────────────────────────────────────────
# The same as each input's `default:` in action.yml, which prepare.bats
# holds them to. A value equal to it is marked in the heading.
default_title=""
default_prerelease=false

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# shown <value> <default>: the value, `none` when empty, marked `(default)`
# when it is the default.
shown() {
  if [ "$1" = "$2" ]; then mark "${1:-none}" "(default)"; else printf '%s' "${1:-none}"; fi
}

# ── token ───────────────────────────────────────────────────────────────────
# Named in the heading for whose it is, and never shown: this step is not
# given it. The job's own is the input's default.
case "$token_given" in
  default) token=$(mark "the job's own" "(default)") ;;
  given) token="one the caller gave" ;;
  none) token="none" ;;
  # Not shown: handed the input itself by mistake, it would be the token.
  *) echo "::error::TOKEN_GIVEN must be default, given or none; what it holds instead is not shown"; exit 2 ;;
esac

# ── gh ──────────────────────────────────────────────────────────────────────
# The runner's own, `gh version 2.83.0 (2025-11-04)` on its first line.
gh_version=$(gh --version | sed -n '1s/^gh version \([^ ]*\).*/\1/p')
tool="gh ${gh_version:-unknown}"

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs under it, and a blank line.
prerelease=${prerelease:-$default_prerelease}
if [ "$prerelease" = true ]; then kind=prerelease; else kind=release; fi
box "👾 8bit industries" "$(emoji "🐙") GITHUB RELEASER" "${tool} · ${kind} ${tag}"
inputs artifact-name "${artifact_name:-none}" \
  directory "$directory" \
  tag "$tag" \
  title "$(shown "$title" "$default_title")" \
  prerelease "$(shown "$prerelease" "$default_prerelease")" \
  token "$token"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the report: the tool and when the release started.
{
  echo "tool=${tool}"
  echo "started-at=$(date +%s)"
} >> "$github_output"
