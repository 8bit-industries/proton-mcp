#!/usr/bin/env bash
# lint-workflows: the 'Lint workflows' step of action.yml.
#
# Runs actionlint over the workflows Prepare found under the paths, with the
# config Prepare chose. actionlint passes each `run:` through the wrapper
# in this directory, shellcheck.sh, to the pinned shellcheck that Install
# put first on the PATH, with the shell-linter.rc lint-shell reads. Its JSON
# is turned into SARIF for the Report step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}           # file the step's outputs are appended to
actionlint_version=${ACTIONLINT_VERSION:?} # the installed release, for the SARIF
config=${CONFIG:?}                         # the config Prepare chose for actionlint
tool=${TOOL:-actionlint}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── configs ─────────────────────────────────────────────────────────────────
# actionlint's config as Prepare chose it, and the repository's own
# .github/configs/shell-linter.rc or, without one, the shared default beside
# these actions, as lint-shell chooses it.
echo "Config: $config"
shellcheckrc=.github/configs/shell-linter.rc
if [ ! -f "$shellcheckrc" ]; then shellcheckrc="$action_path/../../configs/shell-linter.rc"; fi
echo "shellcheckrc: $shellcheckrc"
# For shellcheck.sh, which actionlint starts from another directory.
LINT_SHELLCHECKRC=$(realpath "$shellcheckrc")
export LINT_SHELLCHECKRC

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the linter runs,
# so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── lint ────────────────────────────────────────────────────────────────────
# Exit 1 means findings; anything higher means actionlint itself failed,
# and that fails the step with its own message.
status=0
mapfile -d '' -t files < "$runner_temp/$(basename "$action_path").files"
tool_start "$tool"
actionlint -format '{{json .}}' -shellcheck "$action_path/shellcheck.sh" -config-file "$config" \
  -- "${files[@]}" > "$reports/workflows.json" || status=$?
tool_end
if [ "$status" -gt 1 ]; then
  cat "$reports/workflows.json"
  rm -f "$reports/workflows.json"
  exit "$status"
fi

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per finding, every one an error, its rule the kind of check
# (syntax-check, expression, shellcheck …) with the page that lists them.
# No findings may print nothing or null rather than an empty list.
jq -s --arg version "$actionlint_version" '(.[0] // []) as $found | {
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: {
      name: "actionlint",
      version: $version,
      informationUri: "https://github.com/rhysd/actionlint",
      rules: ([$found[].kind] | unique | map({
        id: .,
        helpUri: "https://github.com/rhysd/actionlint/blob/main/docs/checks.md"
      }))
    } },
    results: [$found[] | {
      ruleId: .kind,
      level: "error",
      message: { text: .message },
      locations: [{ physicalLocation: {
        artifactLocation: { uri: .filepath },
        region: { startLine: .line, startColumn: .column }
      } }]
    }]
  }]
}' "$reports/workflows.json" > "$reports/workflows.sarif"
rm -f "$reports/workflows.json"
exit "$status"
