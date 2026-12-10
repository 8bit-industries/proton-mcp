#!/usr/bin/env bash
# test-shell: the 'Install bats and parallel' step of action.yml.
#
# bats-core publishes no release asset to checksum, so it is fetched at its
# pinned commit, as scan-code/rules.sh fetches its rules: a commit id is its
# own checksum. What was fetched must call itself the pinned version before
# it is installed, with bats-core's own installer. GNU parallel, which bats
# runs the test files side by side with, is its release tarball, checked
# against the pinned sha256; only its one script, in Perl, is installed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}    # this action's directory
runner_temp=${RUNNER_TEMP:?}           # the runner's scratch directory
bats_version=${BATS_VERSION:?}         # pinned bats-core release
bats_commit=${BATS_COMMIT:?}           # the commit of that release's tag
parallel_version=${PARALLEL_VERSION:?} # pinned GNU parallel release
parallel_sha256=${PARALLEL_SHA256:?}   # sha256 of its release tarball
files=${FILES:-1}                      # how many tests Prepare found; with none, nothing is installed
# Where bats and parallel are installed, as <dir>/bin/bats and
# <dir>/bin/parallel. Unset on a runner; .github/scripts/run-action.sh
# passes a directory that outlives the run.
install_dir=${INSTALL_DIR:-$runner_temp/$(basename "$action_path").install}

die() { printf '%s\n' "$1" >&2; exit 1; }

# ── git ─────────────────────────────────────────────────────────────────────
# bats-core is fetched into a repository of its own, whatever a git hook
# hands down: its GIT_DIR, GIT_INDEX_FILE and the rest would override
# `git -C` and point at the repository being committed. The settings of
# `git -c` stay.
mapfile -t git_local < <(git rev-parse --local-env-vars | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)')
unset "${git_local[@]}" git_local

# ── needed ──────────────────────────────────────────────────────────────────
# Nothing to do without a test to run. Each tool is left alone below when
# the pinned release is already where it would go: on a machine, from an
# earlier run.
if [ "$files" = 0 ]; then
  echo "No test to run: bats and parallel are not installed"
  exit 0
fi
[[ "$bats_commit" =~ ^[0-9a-f]{40}$ ]] \
  || die "BATS_COMMIT must be a 40-character commit id; got '${bats_commit}'"

# ── bats ────────────────────────────────────────────────────────────────────
# bats-core at the pinned commit, checked to be that commit. What was
# fetched must call itself the pinned version: a commit bumped without its
# version, or the other way round, stops here, before anything at the
# destination is replaced.
if [ -x "$install_dir/bin/bats" ] && [ "$("$install_dir/bin/bats" --version 2> /dev/null)" = "Bats ${bats_version}" ]; then
  echo "bats ${bats_version} is installed in ${install_dir}"
else
  echo "::group::Install bats"
  work=$(mktemp -d "$runner_temp/$(basename "$action_path").fetch.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  git init -q "$work"
  git -C "$work" fetch -q --depth 1 https://github.com/bats-core/bats-core "$bats_commit"
  git -C "$work" -c advice.detachedHead=false checkout -q FETCH_HEAD
  test "$(git -C "$work" rev-parse HEAD)" = "$bats_commit"
  fetched=$("$work/bin/bats" --version)
  [ "$fetched" = "Bats ${bats_version}" ] \
    || die "commit ${bats_commit} is '${fetched}', not the pinned Bats ${bats_version}"
  mkdir -p "$install_dir"
  "$work/install.sh" "$install_dir"
  echo "::endgroup::"
fi

# ── parallel ────────────────────────────────────────────────────────────────
# The release tarball, checked against the pinned sha256, and out of it only
# the script, parallel-<version>/src/parallel, into <dir>/bin beside bats.
# `parallel --version` names the release on its first line.
first_line() { sed -n 1p; } # reads to the end, so the writer gets no SIGPIPE
if [ -x "$install_dir/bin/parallel" ] \
  && [ "$("$install_dir/bin/parallel" --version 2> /dev/null | first_line)" = "GNU parallel ${parallel_version}" ]; then
  echo "GNU parallel ${parallel_version} is installed in ${install_dir}"
else
  echo "::group::Install GNU parallel"
  download="$runner_temp/$(basename "$action_path").parallel.tar.bz2"
  "$action_path/../../scripts/download.sh" \
    "https://ftp.gnu.org/gnu/parallel/parallel-${parallel_version}.tar.bz2" \
    "$parallel_sha256" "$download"
  mkdir -p "$install_dir/bin"
  tar -xjf "$download" -C "$install_dir/bin" --strip-components=2 "parallel-${parallel_version}/src/parallel"
  chmod +x "$install_dir/bin/parallel"
  "$install_dir/bin/parallel" --version | first_line
  echo "::endgroup::"
fi
