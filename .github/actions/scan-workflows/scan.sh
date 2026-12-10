#!/usr/bin/env bash
# scan-workflows: the 'Scan workflows' step of action.yml.
#
# The repository's own .github/configs/workflow-scanner.yaml when it has one,
# otherwise the shared default in .github/configs, beside these actions.
# Always passed explicitly: zizmor would otherwise look for a config
# relative to each path scanned, not the checkout.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
gh_token=${GH_TOKEN-}                # input `github-token`, for gh and zizmor; empty for none
# gh: no token was given, and the gh CLI's own login stands in for one, so
# the online audits run on a machine too. Unset on a runner; the
# scan-workflows pre-commit hook sets it.
token_given=${TOKEN_GIVEN-}
tool=${TOOL:-zizmor}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── files and config ────────────────────────────────────────────────────────
# The files Prepare found under the paths, less the exclusions, and the
# repository's own .github/configs/<file> or, without one, the shared
# default.
mapfile -d '' -t files < "$runner_temp/$(basename "$action_path").files"
config=.github/configs/workflow-scanner.yaml
if [ ! -f "$config" ]; then config="$action_path/../../configs/workflow-scanner.yaml"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, set as the step's output before the scanner
# runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── online audits ───────────────────────────────────────────────────────────
# The online audits (ref-confusion, known-vulnerable-actions,
# impostor-commit) read every repository a `uses:` names, and every GitHub
# repository a pre-commit config's `repo:` names, through the API, and
# zizmor stops at the first one the token cannot read. A repository's own
# token cannot read another private repository, such as the one this
# action and its pre-commit hooks come from, so each named repository is
# tried first; when any is unreadable the online audits are left out and
# the log says which repositories were the cause. The offline audits still
# run over every file, and their findings still fail the scan.
#
# Without a token (input `github-token` empty) they are left out and nothing
# is tried: zizmor refuses an empty GH_TOKEN, so it is unset. On a machine
# the gh CLI's login is the token, when it is signed in.
online=()
if [ -z "$gh_token" ] && [ "$token_given" = gh ]; then
  if gh_token=$(gh auth token 2> /dev/null) && [ -n "$gh_token" ]; then
    export GH_TOKEN="$gh_token"
  else
    gh_token=""
    echo "::warning::the gh CLI is not signed in: the online audits the Pipeline may run are left out (gh auth login)"
  fi
fi
if [ -z "$gh_token" ]; then
  unset GH_TOKEN
  online=(--no-online-audits)
  echo "Online audits off, no token"
fi
precommit=()
for file in "${files[@]}"; do
  case "$file" in
    .pre-commit-config.y*ml | */.pre-commit-config.y*ml) precommit+=("$file") ;;
  esac
done
mapfile -t repos < <(
  {
    if [ "${#files[@]}" -gt 0 ]; then
      sed -nE 's/^[[:space:]-]*uses:[[:space:]]*["'\'']?([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+)[^@[:space:]]*@.*/\1/p' \
        "${files[@]}"
    fi
    # A hook repository: `repo: https://github.com/<owner>/<name>`, with or
    # without .git. `local` and `meta` name none.
    if [ "${#precommit[@]}" -gt 0 ]; then
      sed -nE 's/^[[:space:]-]*repo:[[:space:]]*["'\'']?https:\/\/github\.com\/([A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+).*/\1/p' \
        "${precommit[@]}" | sed -E 's/\.git$//'
    fi
  } | sort -u
)
unreadable=()
if [ -n "$gh_token" ]; then
  for repo in "${repos[@]}"; do
    if ! gh api "repos/$repo" --silent 2> /dev/null; then unreadable+=("$repo"); fi
  done
fi
if [ "${#unreadable[@]}" -gt 0 ]; then
  online=(--no-online-audits)
  echo "Online audits off, the token cannot read: ${unreadable[*]}"
fi

# ── scan ────────────────────────────────────────────────────────────────────
# zizmor over the files, into SARIF. Each is given by name, so zizmor reads
# no other file of a directory, as it would collect one.
tool_start "$tool"
zizmor --format sarif --min-severity low "${online[@]}" --config "$config" -- "${files[@]}" \
  > "$reports/workflows.sarif"
tool_end

# ── verdict ─────────────────────────────────────────────────────────────────
# Fail on any finding not suppressed in place.
#
# With --format sarif zizmor always exits 0, so the findings decide:
# any it reports (already at or above --min-severity) fail the scan.
found=$(jq '[.runs[].results[]? | select((.suppressions // []) | length == 0)] | length' \
  "$reports/workflows.sarif")
if [ "$found" -gt 0 ]; then exit 1; fi
