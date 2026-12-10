#!/usr/bin/env bash
# lint-markdown: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the lint was called with. It also finds the markdown files,
# so a lint with nothing to read stops here, before anything is installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
input_paths=${PATHS?}                # input `paths`: one per line, empty means the checkout
# true: finding no markdown file is no failure. Unset on a runner; the
# lint-markdown pre-commit hook sets it, since the files it is given may all
# be excluded.
empty_ok=${EMPTY_OK:-false}

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading; exclusions, which leaves out what
# the .ignore files match, and ignore_lines, which reads a list.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── version ─────────────────────────────────────────────────────────────────
# The pinned release, from package.json: the one place it is written.
version=$(jq -r '.dependencies["markdownlint-cli2"]' "$action_path/package.json")

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed; the checkout when none is given. Counted for the
# heading.
mapfile -d '' -t paths < <(ignore_lines <<< "$input_paths")
if [ "${#paths[@]}" -eq 0 ]; then paths=("$default_paths"); fi
if [ "${#paths[@]}" -eq 1 ] && { [ "${paths[0]}" = . ] || [ "${paths[0]}" = ./ ]; }; then
  linting="linting whole repository"
elif [ "${#paths[@]}" -eq 1 ]; then
  linting="linting 1 path"
else
  linting="linting ${#paths[@]} paths"
fi

# ── exclusions ──────────────────────────────────────────────────────────────
# The tracked files under the paths, less what default.ignore beside this
# script and the repository's own .github/configs/markdown-linter.ignore
# match. The default travels with the action, so a Copy has it too and a
# repository's own file can only add to it.
prefix="$runner_temp/$(basename "$action_path")"
exclusions "$action_path/default.ignore" .github/configs/markdown-linter.ignore \
  "$prefix" "${paths[@]}"

# ── markdown files ──────────────────────────────────────────────────────────
# Of those, the files ending in .md, NUL-separated into a file for lint.sh.
files="$prefix.files"
grep -z '\.md$' "$prefix.included" > "$files" || true
count=$(nul_count "$files")
if [ "$count" -eq 1 ]; then linting="${linting} · 1 file"; else linting="${linting} · ${count} files"; fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the input, the configuration, the repository's
# own .ignore when it has one and what the exclusions skipped, and a blank
# line.
box "👾 8bit industries" "$(emoji "📝") MARKDOWN LINTER" "markdownlint-cli2 ${version} · ${linting}"
given_paths=$(printf '%s\n' "${paths[@]}")
inputs paths "$(mark_default "${given_paths%$'\n'}" "$default_paths")"
info config "$(mark_config markdown-linter.yaml)" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the report: the tool and when the lint started. The number of files
# is for a caller that must tell nothing to lint from a failure.
{
  echo "tool=markdownlint-cli2 ${version}"
  echo "started-at=$(date +%s)"
  echo "files=${count}"
} >> "$github_output"

# None is a failure: the lint was asked for, so its paths are wrong. Unless
# the caller said none is fine.
if [ "$count" -eq 0 ] && [ "$empty_ok" != true ]; then
  echo "::error::no markdown file under the paths: ${paths[*]}"
  exit 1
fi
