#!/usr/bin/env bash
# security-gate: the 'Gate' step of action.yml.
#
# Reads the result of every job the gate needs and decides whether the
# Pipeline passed. Draws the 8bit industries heading, one line per job, a
# result box, and the same table in the job summary. Fails the step, and so
# the required check, when the Pipeline did not pass.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}    # this action's directory
step_summary=${GITHUB_STEP_SUMMARY:?}  # file the job summary is appended to
name=${NAME:?}                         # the Component the gate guards, e.g. bootstrap
needs=${NEEDS:?}                       # toJSON(needs) of the gate job
detected=${DETECTED?}                  # 'true' or 'false', from detect-changes
event=${EVENT:?}                       # github.event_name

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading and the result box.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── title ───────────────────────────────────────────────────────────────────
# The boxes and summary read SECURITY GATE, the one gate of every
# Pipeline, followed by the Component it guards: SECURITY GATE · bootstrap.
title="🚧 SECURITY GATE · ${name}"

# ── inputs ──────────────────────────────────────────────────────────────────
# The jobs the gate needs, in order; `detect-changes` must be one of them.
mapfile -t jobs < <(jq -r 'keys_unsorted[]' <<< "$needs")
first=detect-changes
if ! jq -e --arg j "$first" 'has($j)' <<< "$needs" > /dev/null; then
  echo "::error::the gate must need the detect-changes job"
  exit 1
fi
case "$detected" in true | false) ;; *) detected="" ;; esac
if [ "$detected" = true ]; then state="changed"; elif [ "$detected" = false ]; then state="unchanged"; else state="unknown"; fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box and the inputs under it; the blank line after
# them is the one before the line that opens the jobs.
box "👾 8bit industries" "$(emoji "${title%% *}") ${title#* }" "${#jobs[@]} jobs · ${state} · ${event}"
inputs name "$name"
info event "$event" detected "${detected:-unknown}"

# ── verdict per job ─────────────────────────────────────────────────────────
# Failed or cancelled always fails the gate. "skipped" is fine unless the
# paths changed: then nothing checked the change, so every job must succeed.
# A job skipped after an earlier failure is not reported: the failure is.
failed=$(jq '[.[] | select(.result == "failure" or .result == "cancelled")] | length' <<< "$needs")
problems=()
rows=()
for job in "${jobs[@]}"; do
  result=$(jq -r --arg j "$job" '.[$j].result' <<< "$needs")
  verdict=ok why=""
  case "$result" in
    failure | cancelled) verdict=bad ;;
    success) ;;
    skipped)
      if [ "$job" = "$first" ]; then
        verdict=bad why="${first} was skipped"
      elif [ "$detected" = true ]; then
        if [ "$failed" -eq 0 ]; then
          verdict=bad why="skipped although the paths changed"
        else
          why="skipped after a failure"
        fi
      fi ;;
    *) verdict=bad why="result ${result}" ;;
  esac
  if [ "$job" = "$first" ] && [ "$result" = success ] && [ -z "$detected" ]; then
    verdict=bad why="no detected output"
  fi
  if [ "$verdict" = bad ]; then mark="✗"; problems+=("${job}: ${why:-$result}"); else mark="✓"; fi
  if [ "$result" = skipped ] && [ "$verdict" = ok ]; then mark="○"; fi
  rows+=("${mark}"$'\t'"${job}"$'\t'"${result}"$'\t'"${why}")
done

# ── jobs ────────────────────────────────────────────────────────────────────
# One line per job, in the order the gate needs them, between the lines that
# frame what a scan or lint's tool prints.
tool_start jobs
for row in "${rows[@]}"; do
  IFS=$'\t' read -r mark job result why <<< "$row"
  printf '  %s %-24s %s%s\n' "$mark" "$job" "$result" "${why:+ · ${why}}"
done
tool_end

# ── result box ──────────────────────────────────────────────────────────────
# Passed or failed, and how many jobs ran.
ran=$(jq '[.[] | select(.result != "skipped")] | length' <<< "$needs")
if [ "${#problems[@]}" -eq 0 ]; then
  mark="✓" verdict="passed" what="${ran} of ${#jobs[@]} jobs ran"
else
  mark="✗" verdict="failed" what="$(printf '%s; ' "${problems[@]}")"
  what="${what%; }"
fi
box "👾 8bit industries" "$(emoji "${title%% *}") ${title#* }" "$(emoji "$mark") ${verdict} · ${what}"

# ── job summary ─────────────────────────────────────────────────────────────
# The verdict and the table of jobs.
{
  echo "### ${mark} ${title} — ${verdict}, ${state}"
  echo
  echo "| | Job | Result | Why |"
  echo "| --- | --- | --- | --- |"
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r m job result why <<< "$row"
    echo "| ${m} | \`${job}\` | ${result} | ${why} |"
  done
  echo
} >> "$step_summary"

if [ "${#problems[@]}" -gt 0 ]; then
  for problem in "${problems[@]}"; do echo "::error::${problem}"; done
  exit 1
fi
