#!/usr/bin/env bash
# lint-shell: the 'Install linter' step of action.yml.
#
# The release binary, checked against the pinned sha256 before it is
# installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}        # this action's directory
runner_temp=${RUNNER_TEMP:?}               # the runner's scratch directory
shellcheck_version=${SHELLCHECK_VERSION:?} # pinned shellcheck release
shellcheck_sha256=${SHELLCHECK_SHA256:?}   # sha256 of its release asset
# Where the binary is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without it.
if [ -x "$install_dir/shellcheck" ] && "$install_dir/shellcheck" --version 2> /dev/null | grep -qx "version: ${shellcheck_version}"; then
  echo "shellcheck ${shellcheck_version} is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# Download the release asset, check it against the pinned sha256 and
# install the binary from it, folded into one log group. In the archive the
# binary is at shellcheck-v<version>/shellcheck.
echo "::group::Install shellcheck"
download="$runner_temp/$(basename "$action_path").download"
"$action_path/../../scripts/download.sh" \
  "https://github.com/koalaman/shellcheck/releases/download/v${shellcheck_version}/shellcheck-v${shellcheck_version}.linux.x86_64.tar.gz" \
  "$shellcheck_sha256" "$download"
mkdir -p "$install_dir"
tar -xzf "$download" -C "$install_dir" --strip-components=1 "shellcheck-v${shellcheck_version}/shellcheck"
shellcheck --version
echo "::endgroup::"
