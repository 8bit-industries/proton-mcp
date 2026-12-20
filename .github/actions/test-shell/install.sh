#!/usr/bin/env bash
# test-shell: the 'Install bats' step of action.yml.
#
# bats-core with bats-support and bats-assert at the pinned releases, in the
# runner's tool cache, without sudo. A runner that keeps its tool cache, as
# a Runner of ours does, installs each set of versions once; a release is
# refused unless its sha256 matches.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
bats_version=${BATS_VERSION:?}       # bats-core's release, such as v1.14.0
bats_sha256=${BATS_SHA256:?}         # the sha256 of its source archive
support_version=${SUPPORT_VERSION:?} # bats-support's release
support_sha256=${SUPPORT_SHA256:?}   # the sha256 of its source archive
assert_version=${ASSERT_VERSION:?}   # bats-assert's release
assert_sha256=${ASSERT_SHA256:?}     # the sha256 of its source archive
tool_cache=${RUNNER_TOOL_CACHE:?}    # the runner's tool cache, kept by a persistent runner
temp=${RUNNER_TEMP:?}                # the runner's scratch directory
path_file=${GITHUB_PATH:?}           # the runner's PATH file
env_file=${GITHUB_ENV:?}             # the runner's environment file

# ── installed ───────────────────────────────────────────────────────────────
# One folder per set of versions: bats in bin/, the libraries in lib/.
# One job at a time: jobs on one machine share its tool cache.
dir="$tool_cache/bats/$bats_version+support-$support_version+assert-$assert_version"
mkdir -p "$tool_cache/bats"
exec 9> "$tool_cache/bats/.lock"
flock 9
if [[ -x $dir/bin/bats && -f $dir/lib/bats-support/load.bash && -f $dir/lib/bats-assert/load.bash ]]; then
  echo "bats $bats_version, bats-support $support_version and bats-assert $assert_version: installed already."
else
  # ── download ──────────────────────────────────────────────────────────────
  # fetch <repository> <tag> <sha256> <folder>: the release's source
  # archive, checked before it is unpacked into the folder.
  fetch() {
    local archive="$temp/${1##*/}.tar.gz"
    curl -fsSL "https://github.com/$1/archive/refs/tags/$2.tar.gz" -o "$archive"
    echo "$3  $archive" | sha256sum --check --strict
    mkdir -p "$4"
    tar -xzf "$archive" -C "$4" --strip-components=1
  }

  # ── install ───────────────────────────────────────────────────────────────
  # Into a folder beside the final one, then moved in place, so a failed
  # install is never taken for a finished one.
  partial="$dir.partial"
  rm -rf "$partial"
  fetch bats-core/bats-core "$bats_version" "$bats_sha256" "$temp/bats-core"
  "$temp/bats-core/install.sh" "$partial" > /dev/null
  fetch bats-core/bats-support "$support_version" "$support_sha256" "$partial/lib/bats-support"
  fetch bats-core/bats-assert "$assert_version" "$assert_sha256" "$partial/lib/bats-assert"
  rm -rf "$dir"
  mv "$partial" "$dir"
  echo "bats $bats_version, bats-support $support_version and bats-assert $assert_version: installed."
fi

# ── path ────────────────────────────────────────────────────────────────────
# bats on the PATH of the later steps, and its libraries where they load.
echo "$dir/bin" >> "$path_file"
echo "BATS_LIB_PATH=$dir/lib" >> "$env_file"
