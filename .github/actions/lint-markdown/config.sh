#!/usr/bin/env bash
# lint-markdown: the 'Use the repository's config' step of action.yml, which
# hook.sh runs too.
#
# Puts the repository's .github/configs/.markdownlint-cli2.yaml at the root
# of the checkout, where markdownlint-cli2 reads it on top of the 8bit
# style: a file of its own folder applies only to the markdown under it.
# Fails when the repository has one at its root too.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
own=.github/configs/.markdownlint-cli2.yaml # the repository's own config

# ── config ──────────────────────────────────────────────────────────────────
if [[ ! -f $own ]]; then
  echo "No $own: the 8bit style alone."
  exit 0
fi
if [[ -e .markdownlint-cli2.yaml ]]; then
  echo "::error file=.markdownlint-cli2.yaml::two markdownlint configs: keep $own and remove this one"
  exit 1
fi
cp "$own" .markdownlint-cli2.yaml
echo "Config: $own, on top of the 8bit style."
