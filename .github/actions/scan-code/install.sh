#!/usr/bin/env bash
# scan-code: the 'Install opengrep' step of action.yml.
#
# Installs opengrep with its own install script, taken from a pinned commit,
# which refuses a binary whose signature cosign cannot verify.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
commit=${OPENGREP_COMMIT:?}   # the commit of opengrep/opengrep the install script is taken from
version=${OPENGREP_VERSION:?} # the opengrep release to install, such as v2.2.0
temp=${RUNNER_TEMP:?}         # the runner's scratch directory
path_file=${GITHUB_PATH:?}    # the runner's PATH file

# ── install ─────────────────────────────────────────────────────────────────
# The pinned script, which checks the release's signature with cosign. It
# installs under $HOME, and skips that check for a release already there:
# a $HOME of the job's own, in the runner's scratch directory, makes it
# download and check the release every run, whatever another job left.
script="$temp/opengrep-install.sh"
home="$temp/opengrep"
curl -fsSL "https://raw.githubusercontent.com/opengrep/opengrep/$commit/install.sh" -o "$script"
HOME=$home bash "$script" -v "$version" --verify-signatures

# ── path ────────────────────────────────────────────────────────────────────
# The pinned release on the PATH of the later steps, not its `latest` link.
echo "$home/.opengrep/cli/$version" >> "$path_file"
