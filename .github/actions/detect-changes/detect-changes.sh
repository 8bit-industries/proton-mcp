#!/usr/bin/env bash
# detect-changes: the 'Detect changes' step of action.yml.
#
# Did this pull request or push change any of the given paths? Writes
# detected=true or detected=false as the step's output, and lists the
# changed files.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
paths=${PATHS?}           # input `paths`: globs of the caller's paths, one per line
event=${EVENT:?}          # github.event_name
before=${BEFORE-}         # a push's previous tip; empty or zeros otherwise
merge_base=${MERGE_BASE-} # a merge queue's base_sha; empty otherwise
output=${GITHUB_OUTPUT:?} # file the step's outputs are appended to

# ── paths ───────────────────────────────────────────────────────────────────
# Each glob as a git pathspec.
specs=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [[ -n $line ]]; then specs+=(":(glob)$line"); fi
done <<< "$paths"
if [[ ${#specs[@]} -eq 0 ]]; then
  echo "::error::no paths given"
  exit 1
fi

# ── base ────────────────────────────────────────────────────────────────────
# All zeros: a new branch, with no tip before the push.
if [[ $before =~ ^0+$ ]]; then before=""; fi

# The commit HEAD is compared with. A pull request's HEAD is a merge commit,
# whose first parent is the base branch's tip; a merge queue's is compared
# with its base_sha, which holds for every merge method (a rebased one is no
# merge commit); a push is compared with the tip before it. Any other event,
# a manual or scheduled run among them, counts as changed: it has nothing to
# compare with.
base="" why=""
case $event in
  push)
    if [[ -z $before ]]; then
      why="a new branch has no tip before the push"
    elif git cat-file -e "${before}^{commit}" 2> /dev/null; then
      base=$before
    else
      why="the tip before this push is not in the clone"
    fi
    ;;
  merge_group)
    if [[ -n $merge_base ]] && git cat-file -e "${merge_base}^{commit}" 2> /dev/null; then
      base=$merge_base
    else
      why="the merge queue's base is not in the clone"
    fi
    ;;
  pull_request)
    if git rev-parse -q --verify 'HEAD^1^{commit}' > /dev/null; then
      base='HEAD^1'
    else
      why="no earlier commit to compare with"
    fi
    ;;
  # Its HEAD is the base branch's tip, not the change: nothing to compare.
  pull_request_target) why="a pull_request_target run checks out the base, not the change" ;;
  workflow_dispatch) why="a manual run counts as changed" ;;
  *) why="a $event run counts as changed" ;;
esac

# ── changes ─────────────────────────────────────────────────────────────────
# The files under the paths that changed since the base, if there is one.
if [[ -z $base ]]; then
  detected=true
  echo "Changed: $why."
else
  # Into a variable first, so a failing diff fails the step.
  files=$(git diff --name-only "$base" HEAD -- "${specs[@]}")
  if [[ -n $files ]]; then
    detected=true
    echo "Changed under the paths, since $(git rev-parse --short "$base"):"
    while IFS= read -r file; do echo "  $file"; done <<< "$files"
  else
    detected=false
    echo "Nothing under the paths changed since $(git rev-parse --short "$base")."
  fi
fi

# ── output ──────────────────────────────────────────────────────────────────
echo "detected=$detected" >> "$output"
