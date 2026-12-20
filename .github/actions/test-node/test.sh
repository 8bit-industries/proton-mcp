#!/usr/bin/env bash
# test-node: the 'Test Node' step of action.yml, and its pre-commit hook.
#
# Installs the workspace from its lockfile, Chromium for every package that
# depends on Playwright, then runs the root package.json's typecheck, lint
# and test scripts, those it has. Fails when one fails, and when there is
# none.
set -euo pipefail

# ── scripts ─────────────────────────────────────────────────────────────────
# Those of typecheck, lint and test the root package.json has, in that order.
scripts=()
for script in typecheck lint test; do
  if jq -e --arg s "$script" '.scripts[$s] // empty' package.json > /dev/null; then
    scripts+=("$script")
  fi
done
if [[ ${#scripts[@]} -eq 0 ]]; then
  echo "::error file=package.json::no typecheck, lint or test script in package.json"
  exit 1
fi

# ── install ─────────────────────────────────────────────────────────────────
# The workspace, as its lockfile has it.
pnpm install --frozen-lockfile

# ── browsers ────────────────────────────────────────────────────────────────
# Chromium for every package that depends on Playwright, with the system
# libraries it needs only where sudo asks no password: a self-hosted runner,
# or a machine, has them installed once, by hand.
with_deps=()
if ((EUID == 0)) || sudo -n true 2> /dev/null; then with_deps=(--with-deps); fi
while IFS= read -r -d '' manifest; do
  if jq -e '[.dependencies, .devDependencies] | map(. // {} | has("playwright") or has("@playwright/test")) | any' \
    "$manifest" > /dev/null; then
    pnpm --dir "$(dirname "$manifest")" exec playwright install ${with_deps[@]+"${with_deps[@]}"} chromium
  fi
done < <(git ls-files -z -- package.json '**/package.json')

# ── run ─────────────────────────────────────────────────────────────────────
# Every script, each in a group of the log, whatever the one before did,
# kept from the runner's files that change the later steps' PATH and env.
failed=0
for script in "${scripts[@]}"; do
  echo "::group::pnpm $script"
  env -u GITHUB_PATH -u GITHUB_ENV pnpm run "$script" || failed=1
  echo "::endgroup::"
done
exit "$failed"
