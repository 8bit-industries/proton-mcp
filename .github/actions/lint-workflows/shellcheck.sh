#!/usr/bin/env bash
# lint-workflows: the shellcheck actionlint runs on each `run:`, given to it
# by lint.sh as -shellcheck.
#
# actionlint calls shellcheck with --norc, which would ignore the
# repository's shellcheckrc, so this drops --norc and passes the shellcheckrc
# lint.sh chose with --rcfile instead. Every other argument, and the script
# on stdin, go to the pinned shellcheck unchanged.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what lint.sh exports.
shellcheckrc=${LINT_SHELLCHECKRC:?} # absolute path of the shellcheckrc to read

# ── shellcheck ──────────────────────────────────────────────────────────────
args=()
for arg in "$@"; do
  if [ "$arg" != --norc ]; then args+=("$arg"); fi
done
exec shellcheck --rcfile "$shellcheckrc" "${args[@]}"
