#!/usr/bin/env bash
# test-python: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the tests were called with. It also finds the tests under
# the paths and every tracked uv.lock, so a run with nothing to test stops
# here, before anything is installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
uv_version=${UV_VERSION:?}           # pinned uv release
uv_sha256=${UV_SHA256:?}             # sha256 of its release asset
input_paths=${PATHS?}                # input `paths`: one per line, empty means the checkout
# true: finding no test is no failure. Unset on a runner and in the hook.
empty_ok=${EMPTY_OK:-false}

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.

# ── helpers ─────────────────────────────────────────────────────────────────
# box, inputs and info, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed; the checkout when none is given.
paths=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then paths+=("$line"); fi
done <<< "$input_paths"
if [ "${#paths[@]}" -eq 0 ]; then paths=("$default_paths"); fi
if [ "${#paths[@]}" -eq 1 ] && { [ "${paths[0]}" = . ] || [ "${paths[0]}" = ./ ]; }; then
  testing="testing whole repository"
elif [ "${#paths[@]}" -eq 1 ]; then
  testing="testing 1 path"
else
  testing="testing ${#paths[@]} paths"
fi

# ── tests ───────────────────────────────────────────────────────────────────
# Tracked test_*.py and *_test.py under the paths, unittest's own patterns.
# NUL-separated into a file for test.sh.
tests=()
while IFS= read -r -d '' file; do
  case "${file##*/}" in
    test_*.py | *_test.py) tests+=("$file") ;;
  esac
done < <(git ls-files -z -- "${paths[@]}")
list="$runner_temp/$(basename "$action_path").files"
: > "$list"
if [ "${#tests[@]}" -gt 0 ]; then printf '%s\0' "${tests[@]}" > "$list"; fi
count=${#tests[@]}
if [ "$count" -eq 1 ]; then testing="${testing} · 1 test file"; else testing="${testing} · ${count} test files"; fi

# ── dependencies ────────────────────────────────────────────────────────────
# Every tracked uv.lock of the repository, wherever it is: the code under
# test may import what any of them lock. NUL-separated for install.sh.
mapfile -d '' -t lockfiles < <(git ls-files -z -- ':(glob)**/uv.lock')
: > "$runner_temp/$(basename "$action_path").lockfiles"
if [ "${#lockfiles[@]}" -gt 0 ]; then
  printf '%s\0' "${lockfiles[@]}" > "$runner_temp/$(basename "$action_path").lockfiles"
fi
python=$(python3 --version 2>&1)

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs under it, the lockfiles, and a blank
# line.
box "👾 8bit industries" "$(emoji "🐍") PYTHON TESTER" "unittest · ${python} · ${testing}"
inputs paths "$(mark_default "$(printf '%s\n' "${paths[@]}")" "$default_paths")"
if [ "${#lockfiles[@]}" -gt 0 ]; then
  info lockfiles "$(printf '%s\n' "${lockfiles[@]}")"
else
  info lockfiles "none: the standard library only"
fi
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: how many tests there are, the uv release to install,
# and for the report the tool and when the tests started.
{
  echo "files=${count}"
  echo "uv-version=${uv_version}"
  echo "uv-sha256=${uv_sha256}"
  echo "tool=unittest · ${python}"
  echo "started-at=$(date +%s)"
} >> "$github_output"

# None is a failure: the tests were asked for, so their paths are wrong.
# Unless the caller said none is fine.
if [ "$count" -eq 0 ] && [ "$empty_ok" != true ]; then
  echo "::error::no test under the paths: ${paths[*]}"
  exit 1
fi
