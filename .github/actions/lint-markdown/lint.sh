#!/usr/bin/env bash
# lint-markdown: the 'Lint markdown' step of action.yml.
#
# Runs markdownlint-cli2 over the files Prepare found, with the rules of
# the repository's own .github/configs/markdown-linter.yaml when it has one,
# otherwise the shared default in .github/configs, beside these actions, and
# with the 8bit style's own rules in rules/ and the repository's own in
# .github/configs/markdown-linter/rules/. Writes SARIF for the Report step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
# Where install.sh put the linter. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that outlives the run.
install_dir=${INSTALL_DIR:-$runner_temp/$(basename "$action_path").install}
# true: write what can be fixed back to the files (the table of contents, a
# missing line before a heading). Unset on a runner; set it on a machine
# with .github/scripts/run-action.sh lint-markdown --env FIX=true.
fix=${FIX:-false}
tool=${TOOL:-markdownlint-cli2}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── files and config ────────────────────────────────────────────────────────
# The files Prepare wrote, and the repository's own
# .github/configs/<file> or, without one, the shared default.
mapfile -d '' -t files < "$runner_temp/$(basename "$action_path").files"
config=.github/configs/markdown-linter.yaml
if [ ! -f "$config" ]; then config="$action_path/../../configs/markdown-linter.yaml"; fi
echo "Config: $config"
echo "Markdown files: ${#files[@]}"
# None, which Prepare lets through only when told to: nothing to lint.
if [ "${#files[@]}" -eq 0 ]; then exit 0; fi

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the linter runs,
# so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── options ─────────────────────────────────────────────────────────────────
# markdownlint-cli2 takes its options from a file of its own name. Written
# here, so every path in it is absolute and the config can be any file: the
# rules extend the config above, the custom rules are the style's, every
# rules/*.cjs except the helpers they share, then the repository's own, every
# .cjs file directly in its .github/configs/markdown-linter/rules/, and the
# findings go to the log and to SARIF.
options="$runner_temp/$(basename "$action_path").options/.markdownlint-cli2.jsonc"
mkdir -p "$(dirname "$options")"
rules=()
for rule in "$(cd "$action_path/rules" && pwd)"/*.cjs; do
  if [ "$(basename "$rule")" != shared.cjs ]; then rules+=("$rule"); fi
done
own_rules=.github/configs/markdown-linter/rules
own=0
if [ -d "$own_rules" ]; then
  for rule in "$(cd "$own_rules" && pwd)"/*.cjs; do
    if [ -f "$rule" ]; then rules+=("$rule"); own=$((own + 1)); fi
  done
fi
echo "Repository rules: $own"
jq -n --arg config "$(realpath "$config")" --arg sarif "$reports/markdown.sarif" '{
  config: { extends: $config },
  customRules: $ARGS.positional,
  outputFormatters: [
    ["markdownlint-cli2-formatter-default"],
    ["markdownlint-cli2-formatter-sarif", { name: $sarif }]
  ],
  noBanner: true,
  noProgress: true
}' --args "${rules[@]}" > "$options"

# ── lint ────────────────────────────────────────────────────────────────────
# Each file as a literal path (:), not a glob, and no other file: the
# selection is Prepare's. Exit 1 means findings; anything higher means the
# linter itself failed, and that fails the step with its own message.
arguments=(--config "$options" --no-globs)
if [ "$fix" = true ]; then arguments+=(--fix); fi
status=0
tool_start "$tool"
"$install_dir/node_modules/.bin/markdownlint-cli2" "${arguments[@]}" "${files[@]/#/:}" || status=$?
tool_end
if [ "$status" -gt 1 ]; then rm -f "$reports/markdown.sarif"; fi
exit "$status"
