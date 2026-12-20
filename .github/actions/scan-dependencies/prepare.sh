#!/usr/bin/env bash
# scan-dependencies: the 'Prepare' step of action.yml.
#
# Builds osv-scanner's arguments, one per line: the whole repository, the
# repository's config when it has one, and an --x-exclude per glob.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
exclude=${EXCLUDE:-}                    # input `exclude`: globs of directories to leave out, one per line
output=${GITHUB_OUTPUT:?}               # file the step's outputs are appended to
config=.github/configs/osv-scanner.toml # the repository's osv-scanner config, when it has one

# ── arguments ───────────────────────────────────────────────────────────────
# SARIF for the Report step, in the checkout: the action runs in a
# container, which sees the checkout and not the runner's temp directory.
args=(--recursive --format=sarif --output-file=osv-scanner.sarif)
if [[ -f $config ]]; then
  args+=("--config=$config")
fi
while IFS= read -r glob; do
  [[ -n $glob ]] && args+=("--x-exclude=g:$glob")
done <<< "$exclude"
args+=(./)

# ── output ──────────────────────────────────────────────────────────────────
# A delimiter no glob can hold, so a line cannot end the value early.
delimiter="scan_args_$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
{
  echo "scan-args<<$delimiter"
  printf '%s\n' "${args[@]}"
  echo "$delimiter"
} >> "$output"
