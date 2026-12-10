#!/usr/bin/env bash
# version: the 'Install version calculator' step of action.yml.
#
# The release binary, checked against the pinned sha256 before it is
# installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}          # this action's directory
runner_temp=${RUNNER_TEMP:?}                 # the runner's scratch directory
gitversion_version=${GITVERSION_VERSION:?}   # pinned GitVersion release
gitversion_sha256=${GITVERSION_SHA256:?}     # sha256 of its release asset
# Where the binary is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without it. GitVersion
# prints its version as `7.0.1+Branch.main.Sha.<sha>`.
if [ -x "$install_dir/gitversion" ] && "$install_dir/gitversion" --version 2> /dev/null | grep -q "^${gitversion_version//./\\.}+"; then
  echo "gitversion ${gitversion_version} is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# Download the release asset, check it against the pinned sha256 and
# install the binary from it, folded into one log group. The archive holds
# the binary `gitversion` at its root.
echo "::group::Install gitversion"
download="$runner_temp/$(basename "$action_path").download"
"$action_path/../../scripts/download.sh" \
  "https://github.com/GitTools/GitVersion/releases/download/${gitversion_version}/gitversion-linux-x64-${gitversion_version}.tar.gz" \
  "$gitversion_sha256" "$download"
mkdir -p "$install_dir"
tar -xzf "$download" -C "$install_dir" gitversion
"$install_dir/gitversion" --version
echo "::endgroup::"
