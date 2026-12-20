#!/usr/bin/env bash
# test-shell: the 'Test shell' step of action.yml, and its pre-commit hook.
#
# Runs every tracked *.bats with bats, but those the exclude globs leave
# out. Fails when a test fails, and when there is none to run.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment and its arguments:
# what action.yml passes in through env:, or the hook's args.
exclude=${EXCLUDE:-} # input `exclude`: git pathspec globs to leave out, one per line
# The hook's args are globs to leave out too.
if [[ $# -gt 0 ]]; then exclude+=$'\n'$(printf '%s\n' "$@"); fi

# ── tests ───────────────────────────────────────────────────────────────────
# Every tracked *.bats, less what the globs leave out.
pathspecs=('*.bats')
while IFS= read -r glob; do
  if [[ -n $glob ]]; then pathspecs+=(":(exclude,glob)$glob"); fi
done <<< "$exclude"

tests=()
while IFS= read -r -d '' file; do
  tests+=("$file")
done < <(git ls-files -z -- "${pathspecs[@]}")

if [[ ${#tests[@]} -eq 0 ]]; then
  echo "::error::no *.bats test to run"
  exit 1
fi

# ── run ─────────────────────────────────────────────────────────────────────
echo "Running ${#tests[@]} test files."
# Each test stopped after BATS_TEST_TIMEOUT seconds, 300 unless set, and
# none waiting on stdin: a hanging test would hold the runner for hours.
export BATS_TEST_TIMEOUT=${BATS_TEST_TIMEOUT:-300}
bats --timing --print-output-on-failure "${tests[@]}" < /dev/null
