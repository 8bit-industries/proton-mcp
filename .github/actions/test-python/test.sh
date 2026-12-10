#!/usr/bin/env bash
# test-python: the 'Test Python' step of action.yml.
#
# Runs unittest over the test files Prepare found, from the root of the
# checkout, with the python install.sh made and an empty stdin, and turns
# every failing test into a SARIF result at the line its traceback names in
# the checkout, for the Report step.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
python=${PYTHON:-python3}            # install.sh's `python`; the runner's when nothing was installed
tool=${TOOL:-unittest}               # tool and version, for the line above its output; its name when unset
workspace=${GITHUB_WORKSPACE:-$PWD}  # the checkout, which the SARIF's paths are relative to

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── tests and reports ───────────────────────────────────────────────────────
# The tests Prepare wrote, and where the SARIF goes, set as the step's
# output before unittest runs, so the Report step finds it on a failure too.
mapfile -d '' -t tests < "$runner_temp/$(basename "$action_path").files"
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"
echo "Test files: ${#tests[@]}"
# None, which Prepare lets through only when told to: nothing to test.
if [ "${#tests[@]}" -eq 0 ]; then exit 0; fi

# ── test ────────────────────────────────────────────────────────────────────
# unittest takes each test file by its path. Its report, shown and kept for
# the SARIF. An empty stdin: a test that reads input none sends fails at
# once, instead of waiting on a terminal. Without what this step was handed
# for itself (the machine's switches, its own GITHUB_OUTPUT): the code under
# test sees none of it, on a runner or on a machine.
status=0
tool_start "$tool"
env -u INSTALL_DIR -u STAGED -u EMPTY_OK -u FIX -u TOOL -u PYTHON -u GITHUB_OUTPUT \
  "$python" -m unittest -v "${tests[@]}" < /dev/null 2>&1 \
  | tee "$reports/tests.log" || status=$?
tool_end

# ── SARIF ───────────────────────────────────────────────────────────────────
# One result per `FAIL: <test> (<id>)` or `ERROR: <test> (<id>)` block, an
# error, its rule the failing test, its message the test and the exception:
# the first line after the traceback's last frame, since an assertion's diff
# and a chained exception's text follow it. At the last `File "<path>",
# line <n>` of the traceback that is in the checkout; with none, no location.
awk -v workspace="$workspace/" '
  function flush() {
    if (name != "") printf "%s\t%s\t%s\n", name ": " last, file, line
    name = ""
  }
  /^(FAIL|ERROR): / { flush(); name = $0; sub(/^(FAIL|ERROR): /, "", name); file = ""; line = 0; last = "failed"; frame = 0; next }
  /^=+$/ { flush(); next }
  /^-+$/ { next }
  /^Ran [0-9]+ tests? in / { flush(); next }
  name != "" && match($0, /^  File "[^"]+", line [0-9]+/) {
    frame = 1
    where = substr($0, 9, RLENGTH - 8)
    path = where; sub(/", line [0-9]+$/, "", path)
    if (index(path, workspace) == 1) path = substr(path, length(workspace) + 1)
    if (substr(path, 1, 1) != "/") { file = path; line = where; sub(/^.*, line /, "", line) }
    next
  }
  name != "" && frame && NF > 0 && $0 !~ /^ / && $0 !~ /^Traceback/ { last = $0; frame = 0 }
  END { flush() }
' "$reports/tests.log" | jq -R -s '{
  version: "2.1.0",
  "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
  runs: [{
    tool: { driver: { name: "unittest", informationUri: "https://docs.python.org/3/library/unittest.html", rules: [] } },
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
