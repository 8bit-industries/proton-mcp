#!/usr/bin/env bash
# scan-dependencies: the 'Scan lockfiles' step of action.yml.
#
# The repository's own .github/configs/dependency-scanner.toml when it has one,
# otherwise the shared default in .github/configs, beside these actions.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
tool=${TOOL:-osv-scanner}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output, and
# cover, which names what the exclusions leave in.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── targets ─────────────────────────────────────────────────────────────────
# The paths Prepare wrote, searched recursively. When the exclusions leave
# out a file under them, the paths are given as the fewest directories and
# files that hold every tracked file left in and none left out instead:
# osv-scanner's own --x-exclude takes directories only and does not match as
# git does.
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t paths < "$prefix.paths"
# What git does not track is left out the same way: osv-scanner would read
# an untracked lockfile that a pipeline's checkout never has.
targets=("${paths[@]}")
cat "$prefix.excluded" "$prefix.untracked" > "$prefix.unread"
if [ -s "$prefix.unread" ]; then
  targets=()
  while IFS= read -r -d '' entry; do
    if [ "$entry" = ./ ]; then entry=.; fi
    targets+=("${entry%/}")
  done < <(cover "$prefix.included" "$prefix.unread" "${paths[@]}")
  echo "Files left out: $(nul_count "$prefix.excluded"), directories and files scanned: ${#targets[@]}"
  if [ "${#targets[@]}" -eq 0 ]; then
    echo "::error::the exclusions leave nothing under the paths: $(printf '%s ' "${paths[@]}")"
    exit 1
  fi
fi

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own .github/configs/<file> or, without one, the shared
# default.
config=.github/configs/dependency-scanner.toml
if [ ! -f "$config" ]; then config="$action_path/../../configs/dependency-scanner.toml"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the scanner
# runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── scan ────────────────────────────────────────────────────────────────────
# osv-scanner over every lockfile under the targets. Finding no package at
# all is a failure: the scan was asked for, so its paths are wrong.
# osv-scanner exits 128 for that, and its other codes are kept as they are.
# --no-ignore, as git has already split the files: what a .gitignore
# matches is untracked, and left out above. osv-scanner's own reading of
# .gitignore goes wrong in a linked worktree, whose .git is a file: it takes
# the repository above it for the worktree's own, and that one's
# .gitignore, which leaves out its .worktrees/, leaves out every directory
# of the worktree.
status=0
tool_start "$tool"
osv-scanner scan source --config "$config" --recursive --no-ignore \
  --format sarif --output-file "$reports/dependencies.sarif" -- "${targets[@]}" || status=$?
tool_end
if [ "$status" -eq 128 ]; then
  echo "::error::no lockfile, or no package in one, under the paths: $(printf '%s ' "${paths[@]}")"
  exit 1
fi
exit "$status"
