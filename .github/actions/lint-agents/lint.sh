#!/usr/bin/env bash
# lint-agents: the 'Lint agent files' step of action.yml, and its
# pre-commit hook.
#
# Holds the root AGENTS.md to the template with match.awk, and fails on
# every tracked CLAUDE.md. Each finding is an error annotation at its line.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables. As a hook, the
# script's own folder and the repository of `origin`.
action_path=${GITHUB_ACTION_PATH:-$(cd "$(dirname "$0")" && pwd)} # this action's directory
origin=$(git remote get-url origin 2> /dev/null || true)
origin=${origin%.git}
repository=${REPOSITORY-${origin##*[:/]}}                          # owner/name or name; empty when unknown

# ── template ────────────────────────────────────────────────────────────────
# The repository's own, or the 8bit default beside this action.
template=.github/configs/agent-linter.md
if [[ ! -f $template ]]; then template="$action_path/template.agent-linter.md"; fi
echo "Template: $template"

# ── helpers ─────────────────────────────────────────────────────────────────
findings=0

# error <file> <line> <rule> <message>: one finding, as an annotation.
error() {
  echo "::error file=$1,line=$2,title=$3::$4"
  findings=$((findings + 1))
}

# ── agents.md ───────────────────────────────────────────────────────────────
# match.awk prints `<line>\t<rule>\t<message>` per finding, and exits 2 when
# it cannot read the template.
if git ls-files --error-unmatch -- AGENTS.md > /dev/null 2>&1; then
  status=0
  result=$(awk -v template="$template" -v repository="${repository#*/}" \
    -f "$action_path/match.awk" AGENTS.md) || status=$?
  if [[ $status -ne 0 ]]; then exit "$status"; fi
  while IFS=$'\t' read -r line rule message; do
    if [[ -n $line ]]; then error AGENTS.md "$line" "$rule" "$message"; fi
  done <<< "$result"
else
  error AGENTS.md 1 AGENTS001 "no AGENTS.md at the root of the repository"
fi

# ── claude.md ───────────────────────────────────────────────────────────────
# Every tracked CLAUDE.md, anywhere.
while IFS= read -r -d '' file; do
  error "$file" 1 AGENTS002 "a CLAUDE.md: agents read AGENTS.md, so its instructions go there"
done < <(git ls-files -z -- CLAUDE.md '**/CLAUDE.md')

# ── verdict ─────────────────────────────────────────────────────────────────
if [[ $findings -gt 0 ]]; then
  echo "$findings findings."
  exit 1
fi
echo "AGENTS.md follows the template."
