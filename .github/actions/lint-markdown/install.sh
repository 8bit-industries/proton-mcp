#!/usr/bin/env bash
# lint-markdown: the 'Install linter' step of action.yml.
#
# markdownlint-cli2 is an npm package, not a release binary, so there is no
# asset to check against one sha256. package.json pins its version and
# package-lock.json the checksum of it and of every package it needs, and
# `npm ci` installs exactly that or fails. No package's install script runs.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
# Where the linter is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that outlives the run.
install_dir=${INSTALL_DIR:-$runner_temp/$(basename "$action_path").install}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the linter is there, installed from this lockfile: on
# a machine, from an earlier run. A runner starts without it.
if [ -x "$install_dir/node_modules/.bin/markdownlint-cli2" ] \
  && cmp -s "$action_path/package-lock.json" "$install_dir/package-lock.json"; then
  echo "markdownlint-cli2 is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# The two files next to this script, copied to where the packages go, so
# the action's own directory stays as it was checked out.
echo "::group::Install markdownlint-cli2"
mkdir -p "$install_dir"
cp "$action_path/package.json" "$action_path/package-lock.json" "$install_dir/"
(cd "$install_dir" && npm ci --ignore-scripts --no-audit --no-fund)
# What was installed, from the package itself: the linter has no --version.
jq -r '"markdownlint-cli2 \(.version)"' "$install_dir/node_modules/markdownlint-cli2/package.json"
echo "::endgroup::"
