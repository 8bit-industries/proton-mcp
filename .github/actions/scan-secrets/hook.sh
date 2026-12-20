#!/usr/bin/env bash
# scan-secrets: its pre-commit hook, before a push.
#
# Scans the commits a push sends with gitleaks, as the pipeline scans the
# commits of a push or pull request: with the image of gitleaks at the
# release the action pins, the repository's .github/configs/.gitleaks.toml
# when it has one, and its .gitleaksignore. Fails on any finding.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what pre-commit sets
# for a push. Run by hand, the commits no remote branch has yet.
from=${PRE_COMMIT_FROM_REF:-}         # the remote's commit, before the push
to=${PRE_COMMIT_TO_REF:-}             # the commit the push sends
config=.github/configs/.gitleaks.toml # the repository's gitleaks config, when it has one
# The release GITLEAKS_VERSION of action.yml names, pinned by its digest.
image=docker.io/zricethezav/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f

if ! command -v docker > /dev/null; then
  echo "error: the secret scan needs Docker" >&2
  exit 1
fi

# ── commits ─────────────────────────────────────────────────────────────────
# Those of the push, or else those no remote branch has.
if [[ -n $from && -n $to ]]; then
  commits="$from..$to"
else
  commits="HEAD --not --remotes"
fi

# ── scan ────────────────────────────────────────────────────────────────────
# The repository and its git folder, which a linked worktree keeps
# elsewhere, mounted at their own paths, so git finds its objects in the
# container; as the user, so git trusts them.
worktree=$(pwd -P)
git_dir=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)
args=(git --redact --verbose "--log-opts=$commits")
if [[ -f $config ]]; then args+=(--config "$config"); fi

echo "Scanning $commits."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$worktree:$worktree:ro,z" -v "$git_dir:$git_dir:ro,z" -w "$worktree" \
  "$image" "${args[@]}" "$worktree" 2>&1 | tee "$log" || status=$?

# ── git ─────────────────────────────────────────────────────────────────────
# When git fails in the container (a bad range, a repository its user
# doesn't own), gitleaks scans 0 commits and still exits 0.
if grep -q 'stderr is not empty' "$log"; then
  echo "error: git failed in the container, so no commit was scanned" >&2
  exit 1
fi
exit "$status"
