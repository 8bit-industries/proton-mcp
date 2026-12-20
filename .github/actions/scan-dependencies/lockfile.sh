#!/usr/bin/env bash
# scan-dependencies: the 'Fail without a lockfile' step of action.yml.
#
# osv-scanner-action passes when osv-scanner finds no lockfile: its image
# turns that exit code into 0. osv-scanner then writes no SARIF, which this
# step fails on, as the pre-commit hook fails.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:.
sarif=${SARIF:?} # the SARIF osv-scanner writes when it scanned a lockfile

# ── check ───────────────────────────────────────────────────────────────────
if [[ ! -f $sarif ]]; then
  echo "::error::osv-scanner found no lockfile: add one, or switch the scan off with dependencies: false"
  exit 1
fi
