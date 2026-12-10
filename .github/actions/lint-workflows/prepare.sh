#!/usr/bin/env bash
# lint-workflows: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs and the configs the lint reads. It also finds the workflows
# to lint, and fails before any download when there are none.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}           # file the step's outputs are appended to
input_paths=${PATHS?}                      # input `paths`: one per line, empty means the checkout
actionlint_version=${ACTIONLINT_VERSION:?} # pinned actionlint release
actionlint_sha256=${ACTIONLINT_SHA256:?}   # sha256 of its release asset
shellcheck_version=${SHELLCHECK_VERSION:?} # pinned shellcheck release, for each run:
shellcheck_sha256=${SHELLCHECK_SHA256:?}   # sha256 of its release asset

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
# Input `paths`, trimmed; the checkout when none is given.
paths=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then paths+=("$line"); fi
done <<< "$input_paths"
if [ "${#paths[@]}" -eq 0 ]; then paths=("$default_paths"); fi

# ── exclusions ──────────────────────────────────────────────────────────────
# The tracked files under the paths, less what default.ignore beside this
# script and the repository's own .github/configs/workflow-linter.ignore
# match.
prefix="$runner_temp/$(basename "$action_path")"
exclusions "$action_path/default.ignore" .github/configs/workflow-linter.ignore \
  "$prefix" "${paths[@]}"

# ── workflows ───────────────────────────────────────────────────────────────
# Of those, the workflows: a .yml or .yaml in a .github/workflows directory,
# or a .yml or .yaml file named as a path itself. NUL-separated into a file
# for lint.sh. None is a failure: the lint was asked for, so its paths are
# wrong.
files="$prefix.files"
: > "$files"
count=0
while IFS= read -r -d '' file; do
  named=false
  for path in "${paths[@]}"; do
    if [ "$file" = "${path#./}" ]; then named=true; fi
  done
  case "$file" in
    .github/workflows/*.yml | .github/workflows/*.yaml | */.github/workflows/*.yml | */.github/workflows/*.yaml) ;;
    *.yml | *.yaml) if [ "$named" = false ]; then continue; fi ;;
    *) continue ;;
  esac
  printf '%s\0' "$file" >> "$files"
  count=$((count + 1))
done < "$prefix.included"
if [ "$count" -eq 0 ]; then
  echo "::error::no workflow under the paths: $(printf '%s ' "${paths[@]}")"
  exit 1
fi
if [ "$count" -eq 1 ]; then linting="linting 1 workflow"; else linting="linting ${count} workflows"; fi

# ── configs ─────────────────────────────────────────────────────────────────
# The config lint.sh hands actionlint, chosen here once so the heading and
# the lint agree: the repository's own .github/configs/workflow-linter.yaml,
# otherwise the org default beside these actions, which in a Copy is in
# .github/configs/ too. Never actionlint's own .github/actionlint.yaml: a
# repository's settings are in .github/configs/ only, and git ignores that
# file. Also the shellcheckrc that lint.sh hands to shellcheck.
config_file="$action_path/../../configs/workflow-linter.yaml"
config=$(mark_config workflow-linter.yaml)
if own_config workflow-linter.yaml; then
  config_file=.github/configs/workflow-linter.yaml
fi
shellcheckrc=$(mark_config shell-linter.rc)

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the input, the configs, the repository's own
# .ignore when it has one and what the exclusions skipped, and a blank line.
box "👾 8bit industries" "$(emoji "🧽") WORKFLOW LINTER" \
  "actionlint ${actionlint_version} · shellcheck ${shellcheck_version} · ${linting}"
inputs paths "$(mark_default "$(printf '%s\n' "${paths[@]}")" "$default_paths")"
info config "$config" shellcheckrc "$shellcheckrc" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the releases to install, the config to lint with,
# and for the report the tool and when the lint started.
{
  echo "config=${config_file}"
  echo "version=${actionlint_version}"
  echo "sha256=${actionlint_sha256}"
  echo "shellcheck-version=${shellcheck_version}"
  echo "shellcheck-sha256=${shellcheck_sha256}"
  echo "tool=actionlint ${actionlint_version}"
  echo "started-at=$(date +%s)"
} >> "$github_output"
