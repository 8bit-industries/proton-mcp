#!/usr/bin/env bash
# test-python: the 'Test Python' step of action.yml, and its pre-commit hook.
#
# Installs what every tracked uv.lock pins into one environment, then runs
# every tracked test_*.py and *_test.py with unittest, but those the exclude
# globs leave out. Fails when a test fails, and when there is none to run.
set -euo pipefail
# bash 4.4 or newer: mapfile, and empty arrays under set -u. A Mac's own
# /bin/bash is 3.2.
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 404)); then
  echo "error: this needs bash 4.4 or newer, not $BASH_VERSION: on macOS, brew install bash" >&2
  exit 1
fi

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
exclude=${EXCLUDE:-} # input `exclude`: git pathspec globs to leave out, one per line
# The hook's args are globs to leave out too.
if [[ $# -gt 0 ]]; then exclude+=$'\n'$(printf '%s\n' "$@"); fi
# The environment the tests run in: under RUNNER_TEMP, or in a folder of
# its own on a machine.
if [[ -n ${RUNNER_TEMP:-} ]]; then
  venv=$RUNNER_TEMP/test-python.venv
else
  temp=$(mktemp -d)
  trap 'rm -rf "$temp"' EXIT
  venv=$temp/test-python.venv
fi

# ── tests ───────────────────────────────────────────────────────────────────
# Every tracked test_*.py and *_test.py, less what the globs leave out, and
# less those under a dot-directory, whose module name unittest can't make.
excludes=()
while IFS= read -r glob; do
  if [[ -n $glob ]]; then excludes+=(":(exclude,glob)$glob"); fi
done <<< "$exclude"

tests=()
while IFS= read -r -d '' file; do
  tests+=("$file")
done < <(git ls-files -z -- ':(glob)**/test_*.py' ':(glob)**/*_test.py' ':(exclude,glob)**/.*/**' \
  ${excludes[@]+"${excludes[@]}"})
if [[ ${#tests[@]} -eq 0 ]]; then
  echo "::error::no test_*.py or *_test.py test to run"
  exit 1
fi

# ── dependencies ────────────────────────────────────────────────────────────
# What every uv.lock pins, in one environment of the runner's python3: uv
# downloads no other Python. Without a lockfile, the standard library only.
export UV_PYTHON_DOWNLOADS=never
python=python3
mapfile -d '' -t lockfiles < <(git ls-files -z -- ':(glob)**/uv.lock')
if [[ ${#lockfiles[@]} -gt 0 ]]; then
  uv venv --quiet --python python3 "$venv"
  for lockfile in "${lockfiles[@]}"; do
    UV_PROJECT_ENVIRONMENT=$venv uv sync --frozen --inexact --no-install-project \
      --python "$venv/bin/python" --project "$(dirname "$lockfile")"
  done
  python="$venv/bin/python"
fi

# ── run ─────────────────────────────────────────────────────────────────────
echo "Running ${#tests[@]} test files."
"$python" -m unittest -v "${tests[@]}"
