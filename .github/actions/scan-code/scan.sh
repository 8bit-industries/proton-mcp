#!/usr/bin/env bash
# scan-code: the 'Scan code' step of action.yml.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}    # this action's directory
runner_temp=${RUNNER_TEMP:?}           # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}       # file the step's outputs are appended to
tool=${TOOL:-opengrep}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output, and
# cover, which names what the exclusions leave out.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── rule packs and paths ────────────────────────────────────────────────────
# The packs and paths Prepare chose, as opengrep arguments; the packs
# also go to the Report step, as the result it shows.
loaded=$(paste -sd ' ' "$runner_temp/scan-code.packs")
echo "result=rule packs: ${loaded}" >> "$github_output"
prefix="$runner_temp/$(basename "$action_path")"
mapfile -d '' -t paths < "$prefix.paths"
# The rules as rules.sh left them for this run: the packs Prepare chose,
# with the configuration applied.
rules="$runner_temp/scan-code.rules"
config=()
while IFS= read -r pack; do
  config+=(--config "$rules/$pack")
done < "$runner_temp/scan-code.packs"

# ── ignore file ─────────────────────────────────────────────────────────────
# What the exclusions leave out, written where opengrep reads it: a
# .semgrepignore at the root of the checkout, the only place it looks, with
# no flag for another path. It replaces opengrep's built-in list, which
# default.ignore beside this script holds instead.
#
# .semgrepignore is gitignore's syntax, where a glob also matches the
# directories it names, and everything under them, and a name without a
# slash matches at any depth; git's globs, as Prepare matched them, do
# neither. So the file holds no glob of the exclusions: it holds the files
# and directories they left out, each anchored to the root with a leading
# slash, a directory only when it holds no file left in, and a character
# gitignore would read as a wildcard or an escape (* ? [ ] \), or a trailing
# space, written as `?`, the one escape opengrep 1.33.1 matches.
# What git does not track is left out too: opengrep would read an untracked
# file that a pipeline's checkout never has.
cat "$prefix.excluded" "$prefix.untracked" > "$prefix.unread"
{
  echo "# scan-code: what default.ignore and .github/configs/code-scanner.ignore leave out."
  while IFS= read -r -d '' entry; do
    entry=$(printf '%s' "$entry" | sed 's/[][*?\\]/?/g')
    trailing=""
    while [[ $entry == *" " ]]; do
      entry=${entry% }
      trailing+="?"
    done
    printf '/%s%s\n' "${entry#./}" "$trailing"
  done < <(cover "$prefix.unread" "$prefix.included" "${paths[@]}")
} > "$prefix.semgrepignore"
lines=$(grep -vc '^#' "$prefix.semgrepignore" || true)
echo "Files left out: $(nul_count "$prefix.excluded"), lines of .semgrepignore: ${lines}"

# The copy lives only while opengrep runs. On a machine, where the
# pre-commit hook runs this in the working tree, nothing is left behind: a
# repository's own .semgrepignore comes back as it was, and where there was
# none, the copy goes, whether the scan passes, fails or is stopped.
own=""
if [ -e .semgrepignore ]; then
  own="$prefix.semgrepignore.own"
  cp -p .semgrepignore "$own"
fi
put_back() {
  if [ -n "$own" ]; then mv -f "$own" .semgrepignore; else rm -f .semgrepignore; fi
}
trap put_back EXIT
cp "$prefix.semgrepignore" .semgrepignore

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the scanner
# runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── scan ────────────────────────────────────────────────────────────────────
# opengrep over the paths with the packs; its exit status is kept for
# the end, so the rule ids are fixed first. Without --error: a finding alone
# does not fail opengrep, an error of its own does (a rule it cannot read, a
# path that is not there).
#
# --exclude .semgrepignore: the copy is this action's doing, and the
# generic pack's changed-semgrepignore rule would fire on it.
status=0
tool_start "$tool"
opengrep scan --exclude .semgrepignore "${config[@]}" \
  --sarif-output "$reports/code.sarif" -- "${paths[@]}" || status=$?
tool_end

# ── rule ids ────────────────────────────────────────────────────────────────
# Shortened to the rule's own name.
#
# opengrep names a rule after its file's path, the rules checkout
# included: strip that, so a rule reads e.g.
# bash.lang.correctness.unquoted-variable-expansion-in-command.
if [ -f "$reports/code.sarif" ]; then
  prefix="$(printf '%s' "$rules" | sed 's|^/||; s|/|.|g')."
  jq --arg p "$prefix" '
    (.runs[].results[]?.ruleId, .runs[].tool.driver.rules[]?.id) |= ltrimstr($p)
  ' "$reports/code.sarif" > "$reports/code.sarif.tmp"
  mv "$reports/code.sarif.tmp" "$reports/code.sarif"
fi

# ── errors ──────────────────────────────────────────────────────────────────
# The scan fails on an error, every rule of the category security being one,
# and passes on warnings and notes, which the Report step shows all the
# same. A finding's level is its own, or its rule's, as the Report step
# reads it; a finding silenced in place with `# nosemgrep`, which opengrep
# writes with its suppressions, is not one, as the Report step shows none.
if [ "$status" -eq 0 ] && [ -f "$reports/code.sarif" ]; then
  errors=$(jq '[.runs[] | (.tool.driver.rules // [] | map({(.id): (.defaultConfiguration.level // null)}) | add // {}) as $levels
    | .results[]? | select((.suppressions // []) | length == 0)
    | select((.level // $levels[.ruleId] // "warning") == "error")] | length' "$reports/code.sarif")
  if [ "$errors" -gt 0 ]; then status=1; fi
fi
exit "$status"
