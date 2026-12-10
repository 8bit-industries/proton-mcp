#!/usr/bin/env bash
# Copy of the 8bit-industries shared script download.sh; change the source and copy it again.
# Download a file and check it against a sha256 before anything uses it.
#
#   download.sh <url> <sha256> <file>
#
# Run by the Install step of each scan-* and lint-* action, as
# "$GITHUB_ACTION_PATH/../../scripts/download.sh", for the release asset it
# pins. This is the download and the check and nothing else: what to do with
# the file (unpack one member, install a bare binary) differs for every tool
# and stays in its install.sh. A file that fails the check is left where it
# is, and the exit code says so: the caller stops, under `set -e`.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads: its three arguments, nothing from the
# environment.
usage="usage: download.sh <url> <sha256> <file>"
url=${1:?$usage}     # what to download
sha256=${2:?$usage}  # the sha256 it must have
file=${3:?$usage}    # where it goes

# ── download ────────────────────────────────────────────────────────────────
# Fails on an HTTP error rather than saving the error page (-f), and follows
# the redirect a release asset is served through (-L).
curl -sSfL -o "$file" "$url"

# ── check ───────────────────────────────────────────────────────────────────
# --strict: a malformed checksum line is a failure, not a line skipped.
echo "${sha256}  ${file}" | sha256sum --check --strict
