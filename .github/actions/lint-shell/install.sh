#!/usr/bin/env bash
# lint-shell: the 'Install shellcheck' step of action.yml.
#
# The release binary of shellcheck, in the runner's tool cache, refused
# unless its sha256 matches. A runner that keeps its tool cache, as a Runner
# of ours does, installs each version once.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
version=${SHELLCHECK_VERSION:?}   # the release, such as v0.12.0
sha256=${SHELLCHECK_SHA256:?}     # the sha256 of its linux.x86_64 asset
tool_cache=${RUNNER_TOOL_CACHE:?} # the runner's tool cache, kept by a persistent runner
temp=${RUNNER_TEMP:?}             # the runner's scratch directory
path_file=${GITHUB_PATH:?}        # the runner's PATH file

# ── installed ───────────────────────────────────────────────────────────────
# One job at a time: jobs on one machine share its tool cache.
dir="$tool_cache/shellcheck/$version"
mkdir -p "$tool_cache/shellcheck"
exec 9> "$tool_cache/shellcheck/.lock"
flock 9
if [[ -x $dir/shellcheck ]]; then
  echo "shellcheck $version: installed already."
else
  # ── download ──────────────────────────────────────────────────────────────
  # The release's archive, checked before anything is unpacked.
  archive="$temp/shellcheck.tar.xz"
  curl -fsSL "https://github.com/koalaman/shellcheck/releases/download/$version/shellcheck-$version.linux.x86_64.tar.xz" -o "$archive"
  echo "$sha256  $archive" | sha256sum --check --strict

  # ── install ───────────────────────────────────────────────────────────────
  # Unpacked beside the final folder, then moved in place, so a failed
  # install is never taken for a finished one.
  mkdir -p "$tool_cache/shellcheck"
  rm -rf "$dir.partial"
  mkdir "$dir.partial"
  tar -xJf "$archive" -C "$dir.partial" --strip-components=1
  rm -rf "$dir"
  mv "$dir.partial" "$dir"
  echo "shellcheck $version: installed."
fi

# ── path ────────────────────────────────────────────────────────────────────
# Its folder on the PATH of the later steps.
echo "$dir" >> "$path_file"
