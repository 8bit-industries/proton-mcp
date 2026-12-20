#!/usr/bin/env bash
# report: the 'Report' step every check action ends with.
#
# The check's verdict and its findings, from the SARIF the tool wrote: each
# finding once in the log (an annotation, inline on the pull request's
# changed lines, up to the cap; a plain line beyond it), and the job summary:
# the verdict and a table of the findings. It reports only: whether the
# check failed is its step's outcome, passed in, and this never fails.
#
# Run with `if: always()` as "$GITHUB_ACTION_PATH/../../scripts/report.sh",
# from the same checkout as the action.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what the action's
# Report step passes in through env:, and the runner's own variables.
runner_temp=${RUNNER_TEMP:?}           # the runner's scratch directory
step_summary=${GITHUB_STEP_SUMMARY:?}  # file the job summary is appended to
workspace=${GITHUB_WORKSPACE:-$PWD}    # the checkout
title=${TITLE:?}                       # the check, as its job is named, e.g. 🤫 secrets
outcome=${OUTCOME?}                    # the check step's outcome, steps.<id>.outcome
sarif=${SARIF-}                        # a *.sarif, or a directory of them; empty or missing: none
default_level=${DEFAULT_LEVEL:-warning} # a finding's level when neither it nor its rule sets one

# ── limits ──────────────────────────────────────────────────────────────────
# The runner keeps 10 annotations of each level per step, the composite
# action's steps together, and drops the rest silently: past 10 a finding
# goes to the log as a plain line. The summary table carries up to 200.
max_per_level=10
max_rows=200
case "$default_level" in error|warning|note) ;; *) default_level=warning ;; esac

# ── findings ────────────────────────────────────────────────────────────────
# Every result of every run of every report, as one JSON array of
# {level, rule, message, file, line}. The level is the result's own, or its
# rule's default, or DEFAULT_LEVEL; SARIF's "none" counts as a note. A file
# is relative to the checkout, also when a docker action wrote it from
# /github/workspace: a uriBaseId is resolved through the run's
# originalUriBaseIds first. A message is its first line, or the line after
# `Message: ` where it has one, as trivy writes. A result with
# `suppressions` was silenced in
# place (`nosemgrep`, `#trivy:ignore`) and is left out.
findings="$runner_temp/report-findings.json"
reports=()
if [ -d "$sarif" ]; then
  shopt -s nullglob
  reports=("$sarif"/*.sarif)
  shopt -u nullglob
elif [ -n "$sarif" ] && [ -f "$sarif" ]; then
  reports=("$sarif")
fi
# A report jq cannot read counts as none, with a warning: the check's own
# outcome stands either way.
if [ "${#reports[@]}" -gt 0 ] && ! jq -s --arg ws "${workspace}/" --arg default "$default_level" '
    [ .[] | .runs[]? as $run
      | ($run.tool.driver.rules // []) as $rules
      | $run.results[]?
      | select((.suppressions // []) | length == 0)
      | .ruleId as $id
      | (if .ruleIndex != null then $rules[.ruleIndex]
         else ($rules | map(select(.id == $id)) | .[0]) end) as $rule
      | (.locations[0].physicalLocation // {}) as $loc
      | (($run.originalUriBaseIds // {})[$loc.artifactLocation.uriBaseId // ""].uri // "") as $base
      | {
          level: ((.level // $rule.defaultConfiguration.level // $default)
                  | if . == "none" then "note" else . end),
          rule: (if ($id // "") == "" then "unknown" else $id end),
          message: ((.message.text // "") | split("\n")
                    | ((map(select(startswith("Message: ")))[0] // "" | ltrimstr("Message: "))
                       as $m | if $m != "" then $m else (.[0] // "") end)),
          file: (($base + ($loc.artifactLocation.uri // ""))
                 | sub("^file://"; "") | ltrimstr($ws) | ltrimstr("/github/workspace/")
                 | ltrimstr("./")),
          line: ($loc.region.startLine // 0)
        }
    ]' "${reports[@]}" > "$findings" 2> /dev/null; then
  echo "::warning::${title}: could not read ${sarif} as SARIF"
  reports=()
fi
if [ "${#reports[@]}" -eq 0 ]; then echo '[]' > "$findings"; fi
total=$(jq length "$findings")
plural() { if [ "$1" -eq 1 ]; then echo "$1 $2"; else echo "$1 ${2}s"; fi; }

# ── verdict ─────────────────────────────────────────────────────────────────
# Passed or failed, and the findings: none, a count, or, when the check
# failed with no SARIF to count, the log.
case "$outcome" in
  success) mark="✓" state="passed" ;;
  failure) mark="✗" state="failed" ;;
  *) mark="✗" state="did not run (${outcome:-unknown})" ;;
esac
if [ "$total" -gt 0 ]; then
  what=$(plural "$total" finding)
elif [ "$outcome" = failure ] && [ "${#reports[@]}" -eq 0 ]; then
  what="see the log"
else
  what="no findings"
fi
verdict="${mark} ${title}: ${state}, ${what}"
echo "$verdict"

# ── annotations ─────────────────────────────────────────────────────────────
# Each finding once. The first max_per_level of each level as annotations:
# on the check run, and inline on the pull request where the line is one it
# changed. The rest as plain lines, under a plain note. Workflow-command
# escaping: % CR LF in the message, also : and , in a property. A file
# outside the checkout (a path inside an image) gets no file property, or
# GitHub would point at nothing. The fields go through read separated by
# \x1f, which is no whitespace, so an empty one keeps its place.
jq -r --argjson max "$max_per_level" '
  def data: gsub("%"; "%25") | gsub("\r"; "%0D") | gsub("\n"; "%0A");
  def prop: data | gsub(":"; "%3A") | gsub(","; "%2C");
  reduce .[] as $f ({n: {}, out: []}; .n[$f.level] += 1 | .out += [$f + {rank: .n[$f.level]}])
  | .out[] | select(.rank <= $max)
  | [ (if .level == "error" then "error" elif .level == "warning" then "warning" else "notice" end),
      .file, (.file | prop), (.line | tostring), (.rule | prop), (.message | data) ]
  | join("\u001f")' "$findings" |
while IFS=$'\x1f' read -r command file escaped line rule message; do
  location=" "
  if [ -n "$file" ] && [ -f "$workspace/$file" ]; then
    location=" file=${escaped},"
    if [ "$line" -gt 0 ]; then location=" file=${escaped},line=${line},"; fi
  fi
  printf '::%s%stitle=%s::%s\n' "$command" "$location" "$rule" "$message"
done
overflow=$(jq --argjson max "$max_per_level" '[group_by(.level)[] | .[$max:][]] | length' "$findings")
if [ "$overflow" -gt 0 ]; then
  echo "${title}: $(plural "$overflow" finding) past the ${max_per_level} of each level GitHub annotates; every one is in the job summary:"
  jq -r --argjson max "$max_per_level" '[group_by(.level)[] | .[$max:][]][]
    | "  \(.level) \(.rule) \(if .file == "" then "-" elif .line > 0 then "\(.file):\(.line)" else .file end): \(.message)"' "$findings"
fi

# ── job summary ─────────────────────────────────────────────────────────────
# The verdict, then a table of the findings, up to max_rows.
{
  echo "### ${verdict}"
  echo
  if [ "$total" -gt 0 ]; then
    echo "| Severity | Rule | Location | Message |"
    echo "| --- | --- | --- | --- |"
    jq -r --argjson max "$max_rows" '
      def cell: tostring | gsub("\\|"; "\\|") | gsub("`"; "ˋ");
      .[:$max][]
      | "| \(.level) | `\(.rule | cell)` | \(if .file == "" then "–" elif .line > 0 then "`\(.file | cell):\(.line)`" else "`\(.file | cell)`" end) | \(.message | .[:200] | cell) |"' "$findings"
    if [ "$total" -gt "$max_rows" ]; then
      echo
      echo "…and $(( total - max_rows )) more, in the log of this step."
    fi
    echo
  fi
} >> "$step_summary"
