#!/usr/bin/env bash
# lint-shell: the 'Lint shell scripts' step of action.yml.
#
# Runs shellcheck over the shell scripts tracked under the paths, less those
# the exclusions leave out, with the repository's own
# .github/configs/shell-linter.rc when it has one, otherwise the shared
# default in .github/configs, beside these actions. Its JSON is turned into
# SARIF for the Report step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}           # file the step's outputs are appended to
severity=${SEVERITY:?}                     # the lowest level reported: error, warning, info or style
shellcheck_version=${SHELLCHECK_VERSION:?} # the installed release, for the SARIF
# true: finding no shell script is no failure. Unset on a runner; the
# lint-shell pre-commit hook sets it, since the files it is given may all be
# zsh, which shellcheck cannot read.
empty_ok=${EMPTY_OK:-false}
tool=${TOOL:-shellcheck}  # tool and version, for the line above its output; its name when unset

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
config=.github/configs/shell-linter.rc
if [ ! -f "$config" ]; then config="$action_path/../../configs/shell-linter.rc"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the linter runs,
# so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── shell scripts ───────────────────────────────────────────────────────────
# The tracked files under the paths that Prepare left in after the
# exclusions, and of those the shell scripts: by extension, or by
# a first line naming sh, bash, dash, ksh or bats, at any path (/bin/bash,
# /usr/local/bin/bash) or through env, with or without its options
# (env -S bash -e). Bats tests are bash with a `@test` block, and shellcheck
# reads them. zsh is left out: shellcheck does not support it.
shebang='^#![[:space:]]*/([^[:space:]]*/)?(env([[:space:]]+-[^[:space:]]*)*[[:space:]]+)?(sh|bash|dash|ksh|bats)([[:space:]]|$)'
mapfile -d '' -t tracked < "$prefix.included"
files=()
for file in "${tracked[@]}"; do
  [ -f "$file" ] || continue
  case "$file" in
    *.sh|*.bash|*.dash|*.ksh|*.bats) files+=("$file"); continue ;;
  esac
  first=$(head -n 1 -- "$file" 2> /dev/null | tr -d '\0' || true)
  if [[ "$first" =~ $shebang ]]; then files+=("$file"); fi
done
# None is a failure: the lint was asked for, so its paths are wrong. Unless
# the caller said none is fine.
echo "Shell scripts: ${#files[@]}"
if [ "${#files[@]}" -eq 0 ] && [ "$empty_ok" = true ]; then exit 0; fi
if [ "${#files[@]}" -eq 0 ]; then
  echo "::error::no shell script under the paths: $(printf '%s ' "${paths[@]}")"
  exit 1
fi

# ── lint ────────────────────────────────────────────────────────────────────
# Exit 1 means findings; anything higher means shellcheck itself failed,
# and that fails the step with its own message.
status=0
tool_start "$tool"
shellcheck --rcfile "$config" --severity "$severity" --format json1 -- "${files[@]}" \
  > "$reports/shell.json" || status=$?
tool_end
if [ "$status" -gt 1 ]; then
  cat "$reports/shell.json"
  rm -f "$reports/shell.json"
  exit "$status"
fi

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per comment, rule SC<code> with its wiki page. shellcheck's
# levels map to SARIF's: error and warning as they are, info and style to
# note.
jq --arg version "$shellcheck_version" '{
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: {
      name: "shellcheck",
      version: $version,
      informationUri: "https://www.shellcheck.net",
      rules: ([.comments[].code] | unique | map({
        id: "SC\(.)",
        helpUri: "https://www.shellcheck.net/wiki/SC\(.)"
      }))
    } },
    results: [.comments[] | {
      ruleId: "SC\(.code)",
      level: (if .level == "error" then "error" elif .level == "warning" then "warning" else "note" end),
      message: { text: .message },
      locations: [{ physicalLocation: {
        artifactLocation: { uri: .file },
        region: { startLine: .line, startColumn: .column, endLine: .endLine, endColumn: .endColumn }
      } }]
    }]
  }]
}' "$reports/shell.json" > "$reports/shell.sarif"
rm -f "$reports/shell.json"
exit "$status"
