#!/usr/bin/env bash
# lint-python: the 'Install linter' step of action.yml.
#
# The release binary, checked against the pinned sha256 before it is
# installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
ruff_version=${RUFF_VERSION:?}       # pinned Ruff release
ruff_sha256=${RUFF_SHA256:?}         # sha256 of its release asset
# Where the binary is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without it.
if [ -x "$install_dir/ruff" ] && [ "$("$install_dir/ruff" --version 2> /dev/null)" = "ruff ${ruff_version}" ]; then
  echo "ruff ${ruff_version} is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# Download the release asset, check it against the pinned sha256 and
# install the binary from it, folded into one log group. In the archive the
# binary is at ruff-x86_64-unknown-linux-gnu/ruff.
echo "::group::Install ruff"
download="$runner_temp/$(basename "$action_path").download"
"$action_path/../../scripts/download.sh" \
  "https://github.com/astral-sh/ruff/releases/download/${ruff_version}/ruff-x86_64-unknown-linux-gnu.tar.gz" \
  "$ruff_sha256" "$download"
mkdir -p "$install_dir"
tar -xzf "$download" -C "$install_dir" --strip-components=1 ruff-x86_64-unknown-linux-gnu/ruff
ruff --version
echo "::endgroup::"
