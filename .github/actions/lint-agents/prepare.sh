#!/usr/bin/env bash
# lint-agents: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the lint was called with and the repository the template's
# {{repository}} stands for.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?} # this action's directory
runner_temp=${RUNNER_TEMP:?}        # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}    # file the step's outputs are appended to
input_paths=${PATHS?}               # input `paths`: one per line, empty means the checkout

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading, and exclusions, which leaves out
# what the .ignore files match.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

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

# ── repository ──────────────────────────────────────────────────────────────
# owner/name, from the checkout's origin remote, which a runner's checkout
# and a clone on a machine both have: the name of a worktree's folder is not
# the repository's. Without one, {{repository}} stands for any name.
repository=$(git remote get-url origin 2> /dev/null || true)
repository=${repository%.git}
repository=${repository%/}
if [[ "$repository" =~ ([^/:]+)/([^/:]+)$ ]]; then
  repository="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
else
  repository=""
fi


# ── exclusions ──────────────────────────────────────────────────────────────
# The tracked files under the paths, less what default.ignore beside this
# script and the repository's own .github/configs/agent-linter.ignore match,
# for lint.sh to pick AGENTS.md and any CLAUDE.md from.
mapfile -d '' -t targets < "$paths"
exclusions "$action_path/default.ignore" .github/configs/agent-linter.ignore \
  "$runner_temp/$(basename "$action_path")" "${targets[@]}"

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs, the configuration, the repository,
# the repository's own .ignore when it has one and what the exclusions
# skipped, and a blank line.
box "👾 8bit industries" "$(emoji "🤖") AGENT LINTER" "agent-linter · ${linting}"
inputs paths "$(mark_default "$(tr '\0' '\n' < "$paths")" "$default_paths")"
info config "$(mark_config agent-linter.md)" repository "${repository:-unknown (no origin remote)}" \
  "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the repository, and for the report the tool and when
# the lint started.
{
  echo "repository=${repository}"
  echo "tool=agent-linter"
  echo "started-at=$(date +%s)"
} >> "$github_output"
