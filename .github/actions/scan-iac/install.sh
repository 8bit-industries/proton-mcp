#!/usr/bin/env bash
# scan-iac: the 'Install scanner' step of action.yml.
#
# The release binary, checked against the pinned sha256 before it is
# installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
trivy_version=${TRIVY_VERSION:?}     # pinned trivy release
trivy_sha256=${TRIVY_SHA256:?}       # sha256 of its release asset
# Where the binary is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without it. trivy prints
# `Version: <version>` first.
if [ -x "$install_dir/trivy" ] \
  && [ "$("$install_dir/trivy" --version 2> /dev/null | sed -n 1p)" = "Version: ${trivy_version}" ]; then
  echo "trivy ${trivy_version} is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# Download the release asset, check it against the pinned sha256 and
# install it, folded into one log group.
echo "::group::Install trivy"
download="$runner_temp/$(basename "$action_path").download"
"$action_path/../../scripts/download.sh" \
  "https://github.com/aquasecurity/trivy/releases/download/v${trivy_version}/trivy_${trivy_version}_Linux-64bit.tar.gz" \
  "$trivy_sha256" "$download"
mkdir -p "$install_dir"
tar -xzf "$download" -C "$install_dir" trivy
echo "::endgroup::"
