#!/usr/bin/env bash
# lint-markdown: its pre-commit hook.
#
# markdownlint-cli2 at the version markdownlint-cli2-action bundles, with
# the 8bit style as its base, as the action runs it. The repository's own
# config goes where the tool reads it, as config.sh puts it in the
# pipeline, and goes again when the lint ends.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
action_path=$(cd "$(dirname "$0")" && pwd)                                # this action's folder
style=$action_path/../../configs/markdownlint/8bit.markdownlint-cli2.yaml # the 8bit style
version=0.24.2                                                            # markdownlint-cli2-action v25.1.0's

if ! command -v npx > /dev/null; then
  echo "error: the markdown lint needs Node.js with npx" >&2
  exit 1
fi

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own, at the root for the lint, removed when it ends.
if [[ -f .github/configs/.markdownlint-cli2.yaml ]]; then
  "$action_path/config.sh"
  trap 'rm -f .markdownlint-cli2.yaml' EXIT
fi

# ── lint ────────────────────────────────────────────────────────────────────
npx --yes "markdownlint-cli2@$version" --config "$style" '**/*.{md,markdown}'
