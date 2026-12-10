#!/usr/bin/env bash
# Copy of the 8bit-industries shared script report.sh; change the source and copy it again.
# Report what an action's step did: a result box with a link to the job
# summary and to what the step produced, then each finding of its SARIF files
# once in the log (an annotation, inline on the pull request's changed lines,
# up to the cap; a plain line beyond it), and the job summary: the verdict,
# what was produced, a table of the findings, and the action's own markdown.
# It is the only place an action reports: the step before it prints only its
# tool's own output. Reports only: whether it failed is that step's outcome,
# passed in, and this never fails the step itself.
#
# Run by every scan, lint, test, build, validate, version, release and deploy action
# as its last step, with `if: always()`, as
# "$GITHUB_ACTION_PATH/../../scripts/report.sh": from the same checkout as
# the action, so a change here is tested with the actions.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what the action's
# Report step passes in through env:, and the runner's own variables.
runner_temp=${RUNNER_TEMP:?}             # the runner's scratch directory
step_summary=${GITHUB_STEP_SUMMARY:?}    # file the job summary is appended to
workspace=${GITHUB_WORKSPACE:-$PWD}      # the checkout, or the working directory
server_url=${GITHUB_SERVER_URL:?}        # e.g. https://github.com
repository=${GITHUB_REPOSITORY:?}        # owner/name
run_id=${GITHUB_RUN_ID:?}                # this workflow run
run_attempt=${GITHUB_RUN_ATTEMPT:?}      # its attempt
title=${TITLE:?}                         # the action, as in its heading, e.g. 🐛 CODE SCANNER
kind=${KIND:-scan}                       # scan, lint, test, build, validate, version, release or deploy, for the wording
tool=${TOOL?}                            # tool and version, e.g. opengrep 1.33.1, for the job summary; empty when Prepare failed
reports_dir=${REPORTS-}                  # directory of the step's *.sarif; empty or missing means no findings
outcome=${OUTCOME?}                      # the step's outcome, steps.<id>.outcome
outcome_before=${OUTCOME_BEFORE-}        # a step's before it, whose failure skips it; may be empty
outcome_after=${OUTCOME_AFTER-}          # a step's after it, whose failure fails the action; may be empty
started_at=${STARTED_AT-}                # Unix time the step started, for the duration; may be empty
result=${RESULT-}                        # one line of what the step produced, e.g. v1.2.0 · 1 file; may be empty
summary_file=${SUMMARY_FILE-}            # markdown of the action's own for the job summary, e.g. the plan; may be empty or missing
links=${LINKS-}                          # what the step produced, one `<label> <url>` per line; may be empty
default_level=${DEFAULT_LEVEL:-warning}  # level of a finding whose SARIF sets none: error, warning or note
check_run_id=${CHECK_RUN_ID-}            # job.check_run_id, for the summary link; empty links to the run

# ── helpers ─────────────────────────────────────────────────────────────────
# box, which draws the result box.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=box.sh
. "$(dirname "${BASH_SOURCE[0]}")/box.sh"

# ── limits ──────────────────────────────────────────────────────────────────
# How much goes into annotations and the summary table, and the level a
# finding gets when neither it nor its rule sets one.
#
# GitHub shows 10 error and 10 warning annotations per step, 50 per job; the
# rest would be dropped silently. The summary table carries every finding.
max_annotations=50
max_rows=200

case "$default_level" in error|warning|note) ;; *) default_level=warning ;; esac

# ── wording ─────────────────────────────────────────────────────────────────
# What ran, for the result box and the summary. Only a scan or a lint has
# findings below its failing threshold; for the others a finding fails.
case "$kind" in
  lint) tool_noun=linter took="Lint took" ;;
  test) tool_noun="test runner" took="Tests took" ;;
  build) tool_noun=build took="Build took" ;;
  validate) tool_noun=validation took="Validation took" ;;
  version) tool_noun="version calculator" took="Versioning took" ;;
  release) tool_noun=release took="Release took" ;;
  deploy) tool_noun=deploy took="Deploy took" ;;
  *) tool_noun=scanner took="Scan took" ;;
esac
case "$kind" in scan | lint) threshold=" below the failing threshold" ;; *) threshold="" ;; esac

# ── findings ────────────────────────────────────────────────────────────────
# Every finding of every report, flattened into one JSON file.
#
# Every result of every run in every report, as one JSON array of
# {level, rule, message, file, line}. The level is the result's own, or its
# rule's default, or DEFAULT_LEVEL; SARIF's "none" counts as a note. A file
# is relative to the checkout: a uriBaseId is resolved through the run's
# originalUriBaseIds first (trivy writes paths relative to its scan target,
# not the checkout). A result with `suppressions` was silenced in
# place (`nosemgrep`, `#trivy:ignore`) and is left out.
findings="$runner_temp/report-findings.json"
reports=()
if [ -n "$reports_dir" ]; then
  shopt -s nullglob
  reports=("$reports_dir"/*.sarif)
  shopt -u nullglob
fi
if [ "${#reports[@]}" -gt 0 ]; then
  jq -s --arg ws "${workspace}/" --arg default "$default_level" '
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
          rule: ($id // "unknown"),
          message: ((.message.text // "") | split("\n")[0]),
          file: (($base + ($loc.artifactLocation.uri // ""))
                 | sub("^file://"; "") | ltrimstr($ws) | ltrimstr("./")),
          line: ($loc.region.startLine // 0)
        }
    ]' "${reports[@]}" > "$findings"
else
  echo '[]' > "$findings"
fi

# ── counts ──────────────────────────────────────────────────────────────────
# Findings per level, and a word to go with a count.
count() { jq --arg l "$1" '[.[] | select(.level == $l)] | length' "$findings"; }
total=$(jq length "$findings")
errors=$(count error)
warnings=$(count warning)
notes=$(count note)
plural() { if [ "$1" -eq 1 ]; then echo "$1 $2"; else echo "$1 ${2}s"; fi; }

# ── result box ──────────────────────────────────────────────────────────────
# Passed or failed and why, findings per level, and how long the scan
# took. The tool is not repeated: the heading already names it.
# A started-at that is not a Unix time is ignored, rather than failing the
# report on the arithmetic below.
case "$started_at" in '' | *[!0-9]*) started_at="" ;; esac
duration=""
if [ -n "$started_at" ]; then
  now=$(date +%s)
  elapsed=$((now - started_at))
  if [ "$elapsed" -ge 60 ]; then
    duration="$((elapsed / 60))m $((elapsed % 60))s"
  else
    duration="${elapsed}s"
  fi
fi
counts=()
if [ "$errors" -gt 0 ]; then counts+=("$(plural "$errors" error)"); fi
if [ "$warnings" -gt 0 ]; then counts+=("$(plural "$warnings" warning)"); fi
if [ "$notes" -gt 0 ]; then counts+=("$(plural "$notes" note)"); fi

# A step before that failed, or one after when this one passed, is the
# action's outcome: for an action whose own expression cannot pick the first
# failure, as .github/scripts/run-action.sh works out no `&&` or `||`.
if [ "$outcome_before" = failure ]; then outcome=failure; fi
if [ "$outcome" = success ] && [ "$outcome_after" = failure ]; then outcome=failure; fi

case "$outcome" in
  success)
    mark="✓" state="passed"
    if [ "$total" -eq 0 ]; then
      what="no findings"
    else
      what="$(plural "$total" finding)${threshold}"
    fi
    ;;
  failure)
    mark="✗" state="failed"
    if [ "$total" -eq 0 ]; then
      what="the ${tool_noun} itself, see the log above"
    else
      what="$(plural "$total" finding)"
    fi
    ;;
  *)
    mark="✗" state="did not run" what="${outcome:-unknown}"
    ;;
esac

detail=""
if [ "${#counts[@]}" -gt 0 ]; then
  joined=$(printf ' · %s' "${counts[@]}")
  detail="${joined# · }"
fi
if [ -n "$duration" ]; then detail="${detail:+${detail} · }${took} ${duration}"; fi
# The title's emoji and the mark padded by emoji, so the text after each
# lines up with the line above. A title that starts with a word, not an
# emoji, is drawn as it is.
heading=$title
case "$title" in
  *" "*)
    printf -v code '%d' "'${title:0:1}"
    # From U+231A (⌚), as width_of counts emoji: below it, a word.
    if [ "$code" -ge 8986 ]; then heading="$(emoji "${title%% *}") ${title#* }"; fi
    ;;
esac
lines=("👾 8bit industries" "$heading" "$(emoji "$mark") ${state} · ${what}")
if [ -n "$result" ]; then lines+=("$result"); fi
if [ -n "$detail" ]; then lines+=("$detail"); fi
box "${lines[@]}"

# ── summary link ────────────────────────────────────────────────────────────
# The job summary, one click away: the run's page, scrolled to this job.
summary_url="${server_url}/${repository}/actions/runs/${run_id}/attempts/${run_attempt}"
if [ -n "$check_run_id" ]; then summary_url="${summary_url}#summary-${check_run_id}"; fi
echo "  Summary: ${summary_url}"

# ── links ───────────────────────────────────────────────────────────────────
# What the step produced, one click away too: a release, a package, an
# artifact. A line without a URL after its label is left out.
link_lines=()
while read -r label url; do
  if [ -n "$label" ] && [ -n "$url" ]; then link_lines+=("$label"$'\t'"$url"); fi
done <<< "$links"
for entry in "${link_lines[@]}"; do
  printf '  %s: %s\n' "${entry%%$'\t'*}" "${entry#*$'\t'}"
done

# ── findings in the log ─────────────────────────────────────────────────────
# Each finding once, under the box and the link. The first max_annotations
# as annotations: coloured in the log, with file and line, inline on the
# pull request where it is on a line the pull request changed, and on the
# check run always. The rest, which GitHub would drop, as plain lines.
#
# Workflow-command escaping: % CR LF in the message; also : and , in a
# property. A file outside the checkout (a path inside an image) gets no
# file property, or GitHub would point at nothing.
if [ "$total" -gt 0 ]; then echo; fi
jq -r --argjson max "$max_annotations" '
  def data: gsub("%"; "%25") | gsub("\r"; "%0D") | gsub("\n"; "%0A");
  def prop: data | gsub(":"; "%3A") | gsub(","; "%2C");
  .[:$max][]
  | [ (if .level == "error" then "error" elif .level == "warning" then "warning" else "notice" end),
      (.file | prop), (.line | tostring), (.rule | prop), (.message | data) ]
  | @tsv' "$findings" |
while IFS=$'\t' read -r command file line rule message; do
  location=""
  if [ -n "$file" ] && [ -f "$file" ]; then
    location=" file=${file}"
    if [ "$line" -gt 0 ]; then location="${location},line=${line}"; fi
    location="${location},"
  else
    location=" "
  fi
  printf '::%s%stitle=%s::%s\n' "$command" "$location" "$rule" "$message"
done
if [ "$total" -gt "$max_annotations" ]; then
  echo "::warning::${title}: ${total} findings, the first ${max_annotations} annotated; every one is in the job summary."
  jq -r --argjson max "$max_annotations" '.[$max:][] | [ (if .level == "error" then "✗" elif .level == "warning" then "▲" else "·" end),
                 .level, .rule,
                 (if .file == "" then "-" elif .line > 0 then "\(.file):\(.line)" else .file end),
                 (.message | if length > 160 then .[:159] + "…" else . end) ] | @tsv' "$findings" |
    while IFS=$'\t' read -r mark level rule where message; do
      printf '  %s %-7s %s  %s\n      %s\n' "$mark" "$level" "$rule" "$where" "$message"
    done
fi

# ── job summary ─────────────────────────────────────────────────────────────
# The verdict, a table of the findings (up to max_rows) and the tool.
{
  echo "### ${mark} ${title} — ${state}, ${what}"
  echo
  if [ -n "$result" ]; then
    echo "$result"
    echo
  fi
  if [ "${#link_lines[@]}" -gt 0 ]; then
    for entry in "${link_lines[@]}"; do
      echo "- [${entry%%$'\t'*}](${entry#*$'\t'})"
    done
    echo
  fi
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
  if [ -n "$summary_file" ] && [ -s "$summary_file" ]; then
    cat "$summary_file"
    echo
  fi
  echo "${tool}${duration:+ · ${took,} ${duration}}"
  echo
} >> "$step_summary"
