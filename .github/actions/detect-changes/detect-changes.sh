#!/usr/bin/env bash
# detect-changes: the 'Detect changes' step of action.yml. Did this pull request
# or push change any of the given paths?
#
# Compares HEAD with the tip of the base branch on a pull request, and with
# the branch's tip before the push on a push (action.yml says why) and writes `detected=true` or `detected=false` as the
# step's output. A manual run always counts as changed. Draws the 8bit
# industries heading with the paths under it, then a result box, the
# changed files in the log, and the same in the job summary.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}    # this action's directory
github_output=${GITHUB_OUTPUT:?}       # file the step's outputs are appended to
step_summary=${GITHUB_STEP_SUMMARY:?}  # file the job summary is appended to
input_paths=${PATHS?}                  # input `paths`: globs, one per line
event=${EVENT:?}                       # github.event_name
before=${BEFORE-}                      # github.event.before: a push's previous tip; empty otherwise
ref_name=${GITHUB_REF_NAME:?}          # the branch pushed to, or <n>/merge on a pull request
head_ref=${GITHUB_HEAD_REF-}           # a pull request's branch; empty otherwise
base_ref=${GITHUB_BASE_REF-}           # a pull request's target branch; empty otherwise

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading and the result box.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
plural() { if [ "$1" -eq 1 ]; then echo "$1 $2"; else echo "$1 ${2}s"; fi; }

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed, each a git glob pathspec. None is an error: the
# Component would never count as changed.
globs=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then globs+=("$line"); fi
done <<< "$input_paths"
if [ "${#globs[@]}" -eq 0 ]; then echo "::error::no paths given"; exit 1; fi
specs=()
for glob in "${globs[@]}"; do specs+=(":(glob)$glob"); done

# ── compared ────────────────────────────────────────────────────────────────
# The commit HEAD is compared with. A pull request's HEAD is its merge commit,
# so its first parent is the base branch's tip. A push compares with the tip
# before it, so several commits pushed at once are all seen.
head=$(git rev-parse --short HEAD)
base=""
case "$before" in
  "" | *[!0]*) ;;
  *) before="" ;; # all zeros: a new branch, with no tip before the push
esac
nothing="no earlier commit to compare with"
if [ "$event" = push ] && [ -n "$before" ]; then
  # A tip the clone does not have, as after a force push: the commits of
  # this push cannot be told from the rest, so it counts as changed.
  if git cat-file -e "${before}^{commit}" 2> /dev/null; then
    base=$before
  else
    nothing="the tip before this push is not in the clone"
  fi
elif git rev-parse -q --verify "HEAD^1^{commit}" > /dev/null; then
  base="HEAD^1"
fi
if [ -n "$base" ]; then parent=$(git rev-parse --short "$base"); else parent=none; fi
if [ -n "$head_ref" ]; then
  branch=$head_ref against="${base_ref} (${parent})" compared="merge commit ${head}"
else
  branch=$ref_name against="${ref_name} before this push (${parent})" compared="${head}"
fi
if [ "$event" = workflow_dispatch ]; then against="nothing: a manual run counts as changed"; fi
if [ -z "$base" ]; then against="nothing: ${nothing}"; fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box and the parameters and info under it; the blank
# line after them is the one before the line that opens the diff.
box "👾 8bit industries" "$(emoji "🕵️") CHANGE DETECTOR" "git diff ${parent} ${head} · $(plural "${#globs[@]}" path)"
inputs paths "$(printf '%s\n' "${globs[@]}")"
info event "$event" branch "$branch" commit "$compared" against "$against"

# ── diff ────────────────────────────────────────────────────────────────────
# The files under the paths that differ from the base, with the total beside
# them, between the lines that frame what a scan or lint's tool prints. A
# manual run, or no base to compare with, counts as changed.
files=()
tool_start "git diff"
if [ "$event" = workflow_dispatch ]; then
  echo "Calculating differences ... skipped: a manual run counts as changed"
  changed=true what="manual run, counted as changed"
elif [ -z "$base" ]; then
  echo "Calculating differences ... skipped: ${nothing}"
  changed=true what="nothing to compare with, counted as changed"
else
  echo "Calculating differences between ${parent} and ${head} ..."
  total=$(git diff --name-only "$base" HEAD | wc -l)
  # Into a variable first: a diff that fails, on a path git rejects, then
  # fails the step instead of reading as no file changed.
  listed=$(git diff --name-only "$base" HEAD -- "${specs[@]}")
  if [ -n "$listed" ]; then mapfile -t files <<< "$listed"; fi
  echo "  $(plural "$total" file) changed, ${#files[@]} under the paths"
  if [ "${#files[@]}" -gt 0 ]; then
    changed=true what="$(plural "${#files[@]}" file)"
  else
    changed=false what="none of the paths changed"
  fi
fi
tool_end
echo "detected=${changed}" >> "$github_output"

# ── result box ──────────────────────────────────────────────────────────────
# Changed or not and why, then the changed files, one per line.
if [ "$changed" = true ]; then mark="●" state="changed"; else mark="○" state="unchanged"; fi
box "👾 8bit industries" "$(emoji "🕵️") CHANGE DETECTOR" "$(emoji "$mark") ${state} · ${what}"
if [ "${#files[@]}" -gt 0 ]; then
  echo
  printf '  %s\n' "${files[@]}"
fi

# ── job summary ─────────────────────────────────────────────────────────────
# The verdict and the changed files.
{
  echo "### ${mark} 🕵️ CHANGE DETECTOR — ${state}, ${what}"
  echo
  if [ "${#files[@]}" -gt 0 ]; then
    echo '```'
    printf '%s\n' "${files[@]}"
    echo '```'
    echo
  fi
} >> "$step_summary"
