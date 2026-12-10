#!/usr/bin/env bash
# scan-code: the 'Install scanner' step of action.yml.
#
# The release binary, checked against the pinned sha256 before it is
# installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}     # this action's directory
runner_temp=${RUNNER_TEMP:?}            # the runner's scratch directory
opengrep_version=${OPENGREP_VERSION:?}  # pinned opengrep release
opengrep_sha256=${OPENGREP_SHA256:?}    # sha256 of its release asset
# Where the binary is installed. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that needs no root.
install_dir=${INSTALL_DIR:-/usr/local/bin}

# ── installed ───────────────────────────────────────────────────────────────
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run. A runner starts without it.
if [ -x "$install_dir/opengrep" ] && [ "$("$install_dir/opengrep" --version 2> /dev/null)" = "$opengrep_version" ]; then
  echo "opengrep ${opengrep_version} is installed in ${install_dir}"
  exit 0
fi

# ── install ─────────────────────────────────────────────────────────────────
# Download the release asset, check it against the pinned sha256 and
# install it, folded into one log group.
echo "::group::Install opengrep"
download="$runner_temp/$(basename "$action_path").download"
"$action_path/../../scripts/download.sh" \
  "https://github.com/opengrep/opengrep/releases/download/v${opengrep_version}/opengrep_manylinux_x86" \
  "$opengrep_sha256" "$download"
mkdir -p "$install_dir"
install -m 0755 "$download" "$install_dir/opengrep"
echo "::endgroup::"
