#!/usr/bin/env bash
# lint-workflows: the 'Install linter' step of action.yml.
#
# The release binaries of actionlint and of the shellcheck it runs on each
# `run:`, each checked against its pinned sha256 before it is installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
actionlint_version=${ACTIONLINT_VERSION:?} # pinned actionlint release
actionlint_sha256=${ACTIONLINT_SHA256:?}   # sha256 of its release asset
shellcheck_version=${SHELLCHECK_VERSION:?} # pinned shellcheck release
shellcheck_sha256=${SHELLCHECK_SHA256:?}   # sha256 of its release asset
# Where the binaries are installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── install ─────────────────────────────────────────────────────────────────
# Download each release asset, check it against the pinned sha256 and
# install the binary from it, each folded into one log group. The runner's
# own shellcheck is replaced, so actionlint runs the pinned one.
# Each is skipped when its pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without them.
mkdir -p "$install_dir"
download="$runner_temp/$(basename "$action_path").download"
if [ -x "$install_dir/actionlint" ] && [ "$("$install_dir/actionlint" -version 2> /dev/null | head -n 1)" = "$actionlint_version" ]; then
  echo "actionlint ${actionlint_version} is installed in ${install_dir}"
else
  echo "::group::Install actionlint"
  "$action_path/../../scripts/download.sh" \
    "https://github.com/rhysd/actionlint/releases/download/v${actionlint_version}/actionlint_${actionlint_version}_linux_amd64.tar.gz" \
    "$actionlint_sha256" "$download"
  tar -xzf "$download" -C "$install_dir" actionlint
  actionlint -version
  echo "::endgroup::"
fi

# In the archive the binary is at shellcheck-v<version>/shellcheck.
if [ -x "$install_dir/shellcheck" ] && "$install_dir/shellcheck" --version 2> /dev/null | grep -qx "version: ${shellcheck_version}"; then
  echo "shellcheck ${shellcheck_version} is installed in ${install_dir}"
else
  echo "::group::Install shellcheck"
  "$action_path/../../scripts/download.sh" \
    "https://github.com/koalaman/shellcheck/releases/download/v${shellcheck_version}/shellcheck-v${shellcheck_version}.linux.x86_64.tar.gz" \
    "$shellcheck_sha256" "$download"
  tar -xzf "$download" -C "$install_dir" --strip-components=1 "shellcheck-v${shellcheck_version}/shellcheck"
  shellcheck --version
  echo "::endgroup::"
fi
