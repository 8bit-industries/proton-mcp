#!/usr/bin/env bash
# test-shell: the 'Test shell scripts' step of action.yml.
#
# Runs bats over the tests Prepare found, from the root of the checkout,
# with an empty stdin, the test files side by side and the tests of one file
# in order, and turns every failing test into a SARIF result at the line
# bats names, for the Report step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
# Where install.sh put bats and parallel. Unset on a runner;
# .github/scripts/run-action.sh passes a directory that outlives the run.
install_dir=${INSTALL_DIR:-$runner_temp/$(basename "$action_path").install}
tool=${TOOL:-bats}  # tool and version, for the line above its output; its name when unset
timeout=${TIMEOUT:?}   # seconds a test may take, 0 for no limit: Prepare's output, checked there

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── tests and reports ───────────────────────────────────────────────────────
# The tests Prepare wrote, and where the SARIF goes, set as the step's
# output before bats runs, so the Report step finds it on a failure too.
mapfile -d '' -t tests < "$runner_temp/$(basename "$action_path").files"
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"
echo "Test files: ${#tests[@]}"
# None, which Prepare lets through only when told to: nothing to test.
if [ "${#tests[@]}" -eq 0 ]; then exit 0; fi

# ── parallel ────────────────────────────────────────────────────────────────
# bats runs the files side by side through GNU parallel, which it looks up
# on the PATH, one job per processor, and the tests of one file in order,
# as a file's tests may build on its setup_file. It refuses that below two
# jobs, so a single processor runs two. --will-cite drops the notice parallel
# prints until it is cited, and its own files go to the scratch directory
# rather than ~/.parallel. Its output comes file by file, in order, so the
# TAP reads as it would one file after another.
PARALLEL_HOME="$runner_temp/$(basename "$action_path").parallel"
export PARALLEL=--will-cite PARALLEL_HOME
PATH="$install_dir/bin:$PATH"
jobs=$(nproc)
if [ "$jobs" -lt 2 ]; then jobs=2; fi

# ── test ────────────────────────────────────────────────────────────────────
# TAP, shown and kept for the SARIF. An empty stdin: a test that reads input
# none sends then fails at once, instead of waiting on a terminal. Without
# what this step was handed for itself (where bats is, the machine's
# switches, its own GITHUB_OUTPUT): the scripts under test see none of it,
# on a runner or on a machine. BATS_TEST_TIMEOUT is the one exception: bats
# hands it on to every test, as it does any variable it reads.
#
# A test that runs past the timeout fails, named, instead of holding the run.
# 0 clears one this step may have inherited, from a bats it runs under. bats
# needs ps or pkill to end a test that ran out: without both, no timeout.
if [ "$timeout" -gt 0 ] && { command -v ps || command -v pkill; } > /dev/null; then
  export BATS_TEST_TIMEOUT=$timeout
else
  if [ "$timeout" -gt 0 ]; then echo "::warning::no ps or pkill on this machine: tests run without a timeout"; fi
  unset BATS_TEST_TIMEOUT
fi
# setsid runs bats in a session with no terminal, as on a runner: a test that
# reaches for /dev/tty fails at once, where in a terminal's background it
# would be stopped, the timeout with it. BusyBox's setsid has no -w, which
# is safe to leave out: bats runs as a child of this script, never a group
# leader, so setsid starts it in place. macOS has none at all: there bats
# runs as before.
session=()
if setsid -w true 2> /dev/null; then session=(setsid -w)
elif command -v setsid > /dev/null; then session=(setsid); fi
# bats runs in the background, so Ctrl-C and a cancelled job, which reach
# this script but not bats' own session, are handed on to it: the whole
# session, every test with it.
fifo="$reports/tests.fifo"
rm -f "$fifo"
mkfifo "$fifo"
tee "$reports/tests.tap" < "$fifo" &
tee_pid=$!
tool_start "$tool"
env -u INSTALL_DIR -u STAGED -u EMPTY_OK -u FIX -u TOOL -u TIMEOUT -u GITHUB_OUTPUT \
  ${session[@]+"${session[@]}"} "$install_dir/bin/bats" --jobs "$jobs" --no-parallelize-within-files \
  --formatter tap --print-output-on-failure "${tests[@]}" < /dev/null > "$fifo" &
bats_pid=$!
stop() { kill -TERM -- "-$bats_pid" 2> /dev/null || kill -TERM "$bats_pid" 2> /dev/null || true; }
trap 'stop; wait "$bats_pid" 2> /dev/null; wait "$tee_pid" 2> /dev/null; rm -f "$fifo"; exit 130' INT
trap 'stop; wait "$bats_pid" 2> /dev/null; wait "$tee_pid" 2> /dev/null; rm -f "$fifo"; exit 143' TERM
status=0
wait "$bats_pid" || status=$?
wait "$tee_pid" || true
trap - INT TERM
rm -f "$fifo"
tool_end

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per `not ok` line, an error, its rule the failing test, at the
# file and line of the first `in test file <file>, line <n>` under it; with
# no such line, the result has no location.
awk '
  function flush() { if (name != "") printf "%s\t%s\t%s\n", name, file, line; name = "" }
  /^not ok [0-9]+ / { flush(); name = $0; sub(/^not ok [0-9]+ /, "", name); file = ""; line = 0; next }
  /^ok [0-9]+ / { flush(); next }
  name != "" && file == "" && match($0, /in test file [^,]+, line [0-9]+/) {
    where = substr($0, RSTART + 13, RLENGTH - 13)
    file = where; sub(/, line [0-9]+$/, "", file)
    line = where; sub(/^.*, line /, "", line)
  }
  END { flush() }
' "$reports/tests.tap" | jq -R -s '{
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: { name: "bats", informationUri: "https://github.com/bats-core/bats-core", rules: [] } },
    results: [split("\n")[] | select(length > 0) | split("\t") | {
      ruleId: "failing-test",
      level: "error",
      message: { text: .[0] },
      locations: (if .[1] == "" then [] else [{ physicalLocation: {
        artifactLocation: { uri: .[1] },
        region: { startLine: (.[2] | tonumber) }
      } }] end)
    }]
  }]
}' > "$reports/tests.sarif"
exit "$status"
