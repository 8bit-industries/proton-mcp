#!/usr/bin/env bash
# test-shell: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the tests were called with. It also finds the tests, so a
# run with nothing to test stops here, before bats is fetched.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}    # this action's directory
runner_temp=${RUNNER_TEMP:?}           # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}       # file the step's outputs are appended to
input_paths=${PATHS?}                  # input `paths`: one per line, empty means the checkout
input_timeout=${TIMEOUT-}              # input `timeout`: seconds per test, 0 for none, empty means 300
bats_version=${BATS_VERSION:?}         # pinned bats-core release
bats_commit=${BATS_COMMIT:?}           # the commit of that release's tag
parallel_version=${PARALLEL_VERSION:?} # pinned GNU parallel release
parallel_sha256=${PARALLEL_SHA256:?}   # sha256 of its release tarball
# true: finding no test is no failure. Unset on a runner; the test-shell
# pre-commit hook sets it, since the scripts it is given may have none.
empty_ok=${EMPTY_OK:-false}

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.
default_timeout=300

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading.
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
# Tracked files under the paths: a test (.bats) is run, a script (.sh,
# .bash) has the test beside it run, if git tracks one. When the paths hold
# any script or test, every tracked test that has no script beside it is run
# too, even when the script has no test of its own: such a test tests the
# repository as a whole (that every script has a test, say), which a change
# to any script can break. NUL-separated into a file for test.sh.
declare -A tracked=() seen=()
mapfile -d '' -t all < <(git ls-files -z)
for file in "${all[@]}"; do tracked[$file]=1; done
tests=()
add() { if [ -n "${tracked[$1]-}" ] && [ -z "${seen[$1]-}" ]; then seen[$1]=1; tests+=("$1"); fi; }
shell=false
while IFS= read -r -d '' file; do
  case "$file" in
    *.bats) add "$file"; shell=true ;;
    *.sh) add "${file%.sh}.bats"; shell=true ;;
    *.bash) add "${file%.bash}.bats"; shell=true ;;
  esac
done < <(git ls-files -z -- "${paths[@]}")
if [ "$shell" = true ]; then
  for file in "${all[@]}"; do
    case "$file" in *.bats) ;; *) continue ;; esac
    if [ -z "${tracked[${file%.bats}.sh]-}" ] && [ -z "${tracked[${file%.bats}.bash]-}" ]; then add "$file"; fi
  done
fi
list="$runner_temp/$(basename "$action_path").files"
: > "$list"
if [ "${#tests[@]}" -gt 0 ]; then printf '%s\0' "${tests[@]}" > "$list"; fi
count=${#tests[@]}
if [ "$count" -eq 1 ]; then testing="${testing} · 1 test file"; else testing="${testing} · ${count} test files"; fi

# ── timeout ─────────────────────────────────────────────────────────────────
# Input `timeout`, the default when none is given: whole seconds only, at
# most six digits, read in base 10 (bash would read 090 as octal) and handed
# on without leading zeros.
timeout=${input_timeout:-$default_timeout}
case "$timeout" in
  '' | *[!0-9]* | ???????*) echo "::error::timeout must be a whole number of seconds, up to 999999, not '${timeout}'"; exit 2 ;;
esac
timeout=$((10#$timeout))

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs under it, and a blank line.
box "👾 8bit industries" "$(emoji "🐚") SHELL TESTER" "bats ${bats_version} · ${testing}"
inputs paths "$(mark_default "$(printf '%s\n' "${paths[@]}")" "$default_paths")" \
  timeout "$(mark_default "$timeout" "$default_timeout")"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the releases to install and how many tests there
# are, and for the report the tool and when the tests started.
{
  echo "version=${bats_version}"
  echo "commit=${bats_commit}"
  echo "parallel-version=${parallel_version}"
  echo "parallel-sha256=${parallel_sha256}"
  echo "files=${count}"
  echo "tool=bats ${bats_version}"
  echo "timeout=${timeout}"
  echo "started-at=$(date +%s)"
} >> "$github_output"

# None is a failure: the tests were asked for, so their paths are wrong.
# Unless the caller said none is fine.
if [ "$count" -eq 0 ] && [ "$empty_ok" != true ]; then
  echo "::error::no test under the paths: ${paths[*]}"
  exit 1
fi
