#!/usr/bin/env bash
# security-gate: the 'Gate' step of action.yml.
#
# Reads the result of every job the gate needs, one line each, and fails
# when the change was not checked: a job failed or was cancelled, or a
# check was skipped although the paths changed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:.
needs=${NEEDS:?}        # input `needs`: toJSON(needs) of the gate job
detected=${DETECTED-}   # input `detected`: 'true' or 'false'; empty when detect-changes did not run

if ! jq -e 'has("detect-changes")' <<< "$needs" > /dev/null; then
  echo "::error::the gate must need the detect-changes job"
  exit 1
fi

# ── jobs ────────────────────────────────────────────────────────────────────
# Each job's result, and why it fails the gate, if it does. A job skipped
# after a failure is not reported: the failure is.
failed=$(jq '[.[] | select(.result == "failure" or .result == "cancelled")] | length' <<< "$needs")
problems=0
while IFS=$'\t' read -r job result; do
  why=""
  case $result in
    success)
      if [[ $job == detect-changes && $detected != true && $detected != false ]]; then
        why="no detected output"
      fi ;;
    failure | cancelled) why=$result ;;
    skipped)
      if [[ $job == detect-changes ]]; then
        why="skipped"
      elif [[ $detected == true && $failed -eq 0 ]]; then
        why="skipped although the paths changed"
      fi ;;
    *) why="result $result" ;;
  esac
  if [[ -n $why ]]; then
    printf '  ✗ %-24s %s\n' "$job" "$result"
    echo "::error::$job: $why"
    problems=$((problems + 1))
  else
    printf '  ✓ %-24s %s\n' "$job" "$result"
  fi
done < <(jq -r 'to_entries[] | [.key, .value.result] | @tsv' <<< "$needs")

# ── verdict ─────────────────────────────────────────────────────────────────
if [[ $problems -gt 0 ]]; then
  echo "Failed: $problems of the jobs did not pass."
  exit 1
fi
if [[ $detected == true ]]; then
  echo "Passed: every check of the change succeeded."
else
  echo "Passed: nothing under the paths changed."
fi
