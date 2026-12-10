#!/usr/bin/env bash
# lint-python: the 'Lint Python' step of action.yml.
#
# Runs Ruff twice over the Python files tracked under the paths, less those
# the exclusions leave out, with the repository's own
# .github/configs/python-linter.toml when it has one, otherwise the shared
# default in .github/configs, beside these actions: `ruff check`, the lint,
# and `ruff format --check`, which finds every file `ruff format` would
# change. Both write the same JSON, turned into one SARIF for the Report
# step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
ruff_version=${RUFF_VERSION:?}       # the installed release, for the SARIF
# true: finding no Python file is no failure. Unset on a runner and in the
# hook.
empty_ok=${EMPTY_OK:-false}
# true: fix what Ruff can fix and format the files first, then lint what is
# left. Unset on a runner; set it on a machine with
# .github/scripts/run-action.sh lint-python --env FIX=true.
fix=${FIX:-false}
tool=${TOOL:-ruff}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── paths and config ────────────────────────────────────────────────────────
# The paths Prepare wrote, and the repository's own
# .github/configs/<file> or, without one, the shared default.
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t paths < "$prefix.paths"
config=.github/configs/python-linter.toml
if [ ! -f "$config" ]; then config="$action_path/../../configs/python-linter.toml"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the linter runs,
# so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── Python files ────────────────────────────────────────────────────────────
# The tracked files under the paths that Prepare left in after the
# exclusions, and of those the Python files: by extension, or by a first
# line naming python, python3 or a version of it, at any path or through
# env.
shebang='^#![[:space:]]*/([^[:space:]]*/)?(env([[:space:]]+-[^[:space:]]*)*[[:space:]]+)?python[0-9.]*([[:space:]]|$)'
mapfile -d '' -t tracked < "$prefix.included"
files=()
for file in "${tracked[@]}"; do
  [ -f "$file" ] || continue
  case "$file" in
    *.py|*.pyi) files+=("$file"); continue ;;
  esac
  first=$(head -n 1 -- "$file" 2> /dev/null | tr -d '\0' || true)
  if [[ "$first" =~ $shebang ]]; then files+=("$file"); fi
done
# None is a failure: the lint was asked for, so its paths are wrong. Unless
# the caller said none is fine.
echo "Python files: ${#files[@]}"
if [ "${#files[@]}" -eq 0 ] && [ "$empty_ok" = true ]; then exit 0; fi
if [ "${#files[@]}" -eq 0 ]; then
  echo "::error::no Python file under the paths: $(printf '%s ' "${paths[@]}")"
  exit 1
fi

# ── lint ────────────────────────────────────────────────────────────────────
# --no-cache: Ruff would otherwise write .ruff_cache into the checkout.
# Exit 1 means findings; anything higher means Ruff itself failed, and that
# fails the step with its own message. With FIX, the fixes and the
# formatting go first.
ruff_args=(--config "$config" --no-cache)
status=0
tool_start "$tool"
# The fixes leave what they cannot fix, a file that does not parse included,
# to the lint below, which reports it: their own failures do not stop here.
if [ "$fix" = true ]; then
  ruff check "${ruff_args[@]}" --fix --quiet -- "${files[@]}" || true
  ruff format "${ruff_args[@]}" --quiet -- "${files[@]}" || true
fi
check=0
ruff check "${ruff_args[@]}" --output-format json -- "${files[@]}" > "$reports/check.json" || check=$?
format=0
ruff format "${ruff_args[@]}" --check --output-format json -- "${files[@]}" > "$reports/format.json" || format=$?
tool_end
# `ruff format --check` exits 2 on a file it cannot parse, and still lists
# it as a finding: an exit above 1 is Ruff failing only when it wrote no
# JSON list of findings.
for pair in "check $check" "format $format"; do
  run=${pair% *} result=${pair#* }
  if [ "$result" -gt 1 ] && ! jq -e 'type == "array"' "$reports/$run.json" > /dev/null 2>&1; then
    cat "$reports/check.json" "$reports/format.json"
    rm -f "$reports/check.json" "$reports/format.json"
    exit "$result"
  fi
  if [ "$result" -ge 1 ]; then status=1; fi
done

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per finding of either run, an error, rule its code (a file
# `ruff format` would change is rule `unformatted`; a file it cannot parse
# is left to the lint, which reports that too), at its file relative to
# the checkout, line and column. A rule with a page in Ruff's docs links it.
jq -s --arg version "$ruff_version" --arg root "$PWD/" '
  (.[0] + (.[1] | map(select(.code != "invalid-syntax")))) as $all | {
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: {
      name: "ruff",
      version: $version,
      informationUri: "https://docs.astral.sh/ruff/",
      rules: ([$all[] | { id: .code, url }] | unique_by(.id) | map(
        { id } + (if .url then { helpUri: .url } else {} end)
      ))
    } },
    results: [$all[] | {
      ruleId: .code,
      level: "error",
      message: { text: .message },
      locations: [{ physicalLocation: {
        artifactLocation: { uri: (.filename | ltrimstr($root)) },
        region: {
          startLine: .location.row, startColumn: .location.column,
          endLine: .end_location.row, endColumn: .end_location.column
        }
      } }]
    }]
  }]
}' "$reports/check.json" "$reports/format.json" > "$reports/python.sarif"
rm -f "$reports/check.json" "$reports/format.json"
exit "$status"
