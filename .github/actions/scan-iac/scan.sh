#!/usr/bin/env bash
# scan-iac: the 'Scan configuration' step of action.yml.
#
# The findings the repository accepts are its own
# .github/configs/iac-scanner.yaml, in trivy's .trivyignore.yaml format,
# when it has one, otherwise the shared default in .github/configs, beside
# these actions. What the exclusions leave out is skipped.
#
# The checks built into the pinned binary only: --skip-check-update keeps
# trivy from fetching a newer, unpinned bundle at run time. trivy takes
# one target, so each path is its own run and its own report; any
# failing run fails the step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
tool=${TOOL:-trivy}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output, and
# cover, which names what the exclusions leave out.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── paths and config ────────────────────────────────────────────────────────
# The paths Prepare wrote, and the repository's own
# .github/configs/<file> or, without one, the shared default.
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t paths < "$prefix.paths"
config=.github/configs/iac-scanner.yaml
if [ ! -f "$config" ]; then config="$action_path/../../configs/iac-scanner.yaml"; fi
echo "Config: $config"

# ── skipped ─────────────────────────────────────────────────────────────────
# What the exclusions leave out, as the fewest directories and files that
# hold none of what they leave in. Not their globs: trivy matches
# --skip-files and --skip-dirs against the path below the target it scans,
# and --skip-dirs a wildcard against directories, where git's globs match
# files from the root. A character that trivy's globs read as a wildcard,
# a class, an alternative or an escape (* ? [ ] { } \) is written as `?`.
# What git does not track is skipped too: trivy reads every file under a
# target, also one a pipeline's checkout never has.
skipped=()
cat "$prefix.excluded" "$prefix.untracked" > "$prefix.unread"
if [ -s "$prefix.unread" ]; then
  mapfile -d '' -t skipped < <(cover "$prefix.unread" "$prefix.included" "${paths[@]}")
fi
echo "Files left out: $(nul_count "$prefix.excluded"), directories and files skipped: ${#skipped[@]}"

# skips <target>: the --skip-dirs and --skip-files options of one run, each
# path relative to the target. Fails when the target is left out whole.
skips() {
  local target=${1#./} entry relative
  target=${target%/}
  if [ "$target" = . ]; then target=""; fi
  options=()
  for entry in "${skipped[@]}"; do
    if [ -z "$target" ]; then
      relative=$entry
    elif [ "$entry" = "$target" ] || [ "$entry" = ./ ] || [[ $entry == */ && $target/ == "$entry"* ]]; then
      return 1
    elif [[ $entry == "$target"/* ]]; then
      relative=${entry#"$target"/}
    else
      continue
    fi
    if [ "$relative" = ./ ]; then return 1; fi
    relative=$(printf '%s' "$relative" | sed 's/[][*?{}\\]/?/g')
    case "$relative" in
      */) options+=(--skip-dirs "${relative%/}") ;;
      *) options+=(--skip-files "$relative") ;;
    esac
  done
}

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the scanner
# runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── scan ────────────────────────────────────────────────────────────────────
# trivy config over each path in turn, one SARIF each, without what the
# exclusions leave out under it; a path they leave out whole is not
# scanned. Any failure fails the step after all have run.
status=0
tool_start "$tool"
for i in "${!paths[@]}"; do
  if ! skips "${paths[i]}"; then
    echo "Left out whole: ${paths[i]}"
    continue
  fi
  trivy config --skip-check-update --ignorefile "$config" "${options[@]}" \
    --severity HIGH,CRITICAL --exit-code 1 \
    --format sarif --output "$reports/iac-${i}.sarif" "${paths[i]}" || status=1
done
tool_end
exit "$status"
