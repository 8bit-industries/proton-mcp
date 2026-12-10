#!/usr/bin/env bash
# lint-shell: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the lint was called with.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}           # file the step's outputs are appended to
input_paths=${PATHS?}                      # input `paths`: one per line, empty means the checkout
input_severity=${SEVERITY?}                # input `severity`: error, warning, info or style
shellcheck_version=${SHELLCHECK_VERSION:?} # pinned shellcheck release
shellcheck_sha256=${SHELLCHECK_SHA256:?}   # sha256 of its release asset

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.
default_severity=warning

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading, and exclusions, which leaves out
# what the .ignore files match.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── severity ────────────────────────────────────────────────────────────────
# One of shellcheck's four levels; anything else stops here, before a
# download.
case "$input_severity" in
  error|warning|info|style) severity=$input_severity ;;
  "") severity=$default_severity ;;
  *) echo "::error::severity must be error, warning, info or style, not '$input_severity'"; exit 2 ;;
esac

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed, NUL-separated into a file for lint.sh; the
# checkout when none is given. Counted for the heading.
paths="$runner_temp/$(basename "$action_path").paths"
: > "$paths"
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then printf '%s\0' "$line" >> "$paths"; fi
done <<< "$input_paths"
if [ ! -s "$paths" ]; then printf '%s\0' "$default_paths" > "$paths"; fi
count=$(tr -cd '\0' < "$paths" | wc -c)
if [ "$(tr -d '\0' < "$paths")" = . ] || [ "$(tr -d '\0' < "$paths")" = ./ ]; then
  linting="linting whole repository"
elif [ "$count" -eq 1 ]; then
  linting="linting 1 path"
else
  linting="linting ${count} paths"
fi

# ── exclusions ──────────────────────────────────────────────────────────────
# The tracked files under the paths, less what default.ignore beside this
# script and the repository's own .github/configs/shell-linter.ignore match,
# for lint.sh to pick the shell scripts from.
mapfile -d '' -t targets < "$paths"
exclusions "$action_path/default.ignore" .github/configs/shell-linter.ignore \
  "$runner_temp/$(basename "$action_path")" "${targets[@]}"

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs, the configuration, the repository's
# own .ignore when it has one and what the exclusions skipped, and a blank
# line.
box "👾 8bit industries" "$(emoji "🐚") SHELL LINTER" "shellcheck ${shellcheck_version} · ${linting} · severity ${severity}"
inputs paths "$(mark_default "$(tr '\0' '\n' < "$paths")" "$default_paths")" severity "$(mark_default "$severity" "$default_severity")"
info config "$(mark_config shell-linter.rc)" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, the severity, and for the
# report the tool and when the lint started.
{
  echo "version=${shellcheck_version}"
  echo "sha256=${shellcheck_sha256}"
  echo "severity=${severity}"
  echo "tool=shellcheck ${shellcheck_version}"
  echo "started-at=$(date +%s)"
} >> "$github_output"
