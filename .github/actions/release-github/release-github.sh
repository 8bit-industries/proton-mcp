#!/usr/bin/env bash
# release-github: the 'Release' step of action.yml.
#
# Creates the release and its tag at the commit of the run, with GitHub's
# own changelog (the pull requests merged since the previous release), the
# run that built it and the assets' checksums as its notes. The first
# release of a repository lists everything up to it. Prints only gh's own
# output: what was released, its link and its notes are for the Report step,
# as outputs.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables. GH_TOKEN is read
# by gh itself.
action_path=${GITHUB_ACTION_PATH:?} # this action's directory
repository=${GH_REPO:?}             # owner/name, where the release goes
directory=${DIRECTORY:?}            # the assets
tag=${TAG:?}                        # the tag to create
title=${RELEASE_TITLE-}             # input `title`; the tag when empty
prerelease=${PRERELEASE:-false}     # 'true' or 'false'
sha=${GITHUB_SHA:?}                 # the commit of the run
run_id=${GITHUB_RUN_ID:?}           # the run, named in the notes
server_url=${GITHUB_SERVER_URL:?}   # https://github.com
runner_temp=${RUNNER_TEMP:?}        # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}    # file the step's outputs are appended to

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── assets ──────────────────────────────────────────────────────────────────
shopt -s nullglob
assets=("$directory"/*)
if [ "${#assets[@]}" -eq 0 ]; then
  echo "::error::${directory} holds no files to release."
  exit 1
fi

# ── tag ─────────────────────────────────────────────────────────────────────
# gh would release an existing tag as it is, wherever it points, and ignore
# --target: a tag that exists fails instead. Only GitHub's 404 says it does
# not; any other failure, a rate limit or an outage, leaves it unknown.
if lookup=$(gh api "repos/${repository}/git/ref/tags/${tag}" 2>&1); then
  echo "::error::The tag ${tag} exists already."
  exit 1
elif [[ "$lookup" != *"HTTP 404"* ]]; then
  echo "::error::Could not check whether the tag ${tag} exists: ${lookup}"
  exit 1
fi

# ── notes ───────────────────────────────────────────────────────────────────
notes="$runner_temp/release-notes.md"
{
  gh api "repos/${repository}/releases/generate-notes" \
    -f tag_name="$tag" \
    -f target_commitish="$sha" \
    --jq .body
  echo
  echo "Built from ${sha} by run ${run_id}."
  echo
  echo '```'
  (cd "$directory" && sha256sum -- *)
  echo '```'
} > "$notes"

# ── release ─────────────────────────────────────────────────────────────────
# gh prints the release's URL when it is done; GitHub's own path to it, by
# its tag, when it printed none.
flags=()
if [ "$prerelease" = true ]; then flags+=(--prerelease); fi
created="$runner_temp/release-github.out"
status=0
tool_start "gh release create"
gh release create "$tag" "${assets[@]}" \
  --target "$sha" \
  --title "${title:-$tag}" \
  --notes-file "$notes" \
  "${flags[@]}" | tee "$created" || status=$?
tool_end
if [ "$status" -ne 0 ]; then exit "$status"; fi
url=$(sed -n 's|^\(https://[^[:space:]]*/releases/tag/[^[:space:]]*\)$|\1|p' "$created" | sed -n '$p')
url=${url:-${server_url}/${repository}/releases/tag/${tag}}

# ── outputs ─────────────────────────────────────────────────────────────────
# For the Report step: what was released, its link, and the notes for the
# job summary.
if [ "${#assets[@]}" -eq 1 ]; then files="1 file"; else files="${#assets[@]} files"; fi
{
  echo "result=${tag} · ${files}"
  echo "url=${url}"
  echo "summary-file=${notes}"
} >> "$github_output"
