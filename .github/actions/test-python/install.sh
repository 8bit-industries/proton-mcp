#!/usr/bin/env bash
# test-python: the 'Install dependencies' step of action.yml.
#
# Makes a virtual environment with the runner's python3 and installs into
# it, with uv, what every uv.lock Prepare found locks. The environment is
# named for the python and the lockfiles' contents, so on a machine a later
# run with the same ones installs nothing. uv is the pinned release binary,
# checked against the pinned sha256 before it is installed, and only when
# there is a lockfile. Hands the Test step its python.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
files=${FILES:-1}                    # how many tests Prepare found; with none, nothing is installed
uv_version=${UV_VERSION:?}           # pinned uv release
uv_sha256=${UV_SHA256:?}             # sha256 of its release asset
# Where uv and the environments go, one directory each. Unset on a runner;
# .github/scripts/run-action.sh passes a directory that outlives the run.
install_dir=${INSTALL_DIR:-$runner_temp/$(basename "$action_path").install}

# ── needed ──────────────────────────────────────────────────────────────────
# Nothing to do without a test to run.
if [ "$files" = 0 ]; then
  echo "No test to run: nothing is installed"
  exit 0
fi

# ── uv ──────────────────────────────────────────────────────────────────────
# Only with a lockfile to install: without one, nothing is downloaded.
# Nothing to do when the pinned release is already where it would go: on a
# machine, from an earlier run; `uv --version` adds its build in brackets.
# In the archive the binary is at uv-x86_64-unknown-linux-gnu/uv. One
# install at a time: two commits on a machine at once would otherwise run a
# uv the other is still unpacking.
mapfile -d '' -t lockfiles < "$runner_temp/$(basename "$action_path").lockfiles"
uv="$install_dir/uv"
mkdir -p "$install_dir"
if command -v flock > /dev/null; then
  exec 8> "$uv.install.lock"
  flock 8
fi
if [ "${#lockfiles[@]}" -eq 0 ]; then
  : # no uv needed
elif [ -x "$uv" ] && installed=$("$uv" --version 2> /dev/null) && [ "${installed%% (*}" = "uv ${uv_version}" ]; then
  echo "uv ${uv_version} is installed in ${install_dir}"
else
  echo "::group::Install uv"
  download="$runner_temp/$(basename "$action_path").download"
  "$action_path/../../scripts/download.sh" \
    "https://github.com/astral-sh/uv/releases/download/${uv_version}/uv-x86_64-unknown-linux-gnu.tar.gz" \
    "$uv_sha256" "$download"
  tar -xzf "$download" -C "$install_dir" --strip-components=1 uv-x86_64-unknown-linux-gnu/uv
  "$uv" --version
  echo "::endgroup::"
fi
exec 8>&-

# ── environment ─────────────────────────────────────────────────────────────
# Named for the python and every lockfile, its path and contents, so a
# change to any of them makes a new one. .installed is written last, so an
# install that broke off is done again.
key=$({
  python3 --version 2>&1
  for lockfile in "${lockfiles[@]}"; do
    printf '%s\n' "$lockfile"
    cat -- "$lockfile"
  done
} | sha256sum | cut -c1-16)
venv="$install_dir/venv-$key"
# One install at a time per environment: two commits on a machine at once
# would otherwise delete what the other is installing into.
if command -v flock > /dev/null; then
  exec 9> "$venv.lock"
  flock 9
fi
if [ -f "$venv/.installed" ]; then
  echo "The dependencies are installed in ${venv}"
else
  # Debian and Ubuntu ship python3's venv module apart, as python3-venv.
  if ! python3 -c 'import ensurepip, venv' 2> /dev/null; then
    echo "::error::python3 cannot make a virtual environment: install its venv module (python3-venv on Debian and Ubuntu)"
    exit 1
  fi
  echo "::group::Install dependencies"
  rm -rf "$venv"
  python3 -m venv "$venv"
  # What each lock pins, exactly and checked against its hashes (--frozen:
  # the lock as committed, never resolved again), into the one environment
  # without taking out what another lock put there (--inexact). The
  # dependencies only, not the project itself, and wheels only: a source
  # distribution would run its build script here, on a runner and on every
  # commit (--no-build). Always the environment's python, never one uv
  # finds or downloads: one the lock does not allow fails the sync.
  for lockfile in "${lockfiles[@]}"; do
    UV_PROJECT_ENVIRONMENT="$venv" UV_PYTHON_DOWNLOADS=never \
      "$uv" sync --frozen --inexact --no-install-project --no-build --python "$venv/bin/python" --project "$(dirname "$lockfile")"
  done
  touch "$venv/.installed"
  echo "::endgroup::"
fi
echo "python=${venv}/bin/python" >> "$github_output"
