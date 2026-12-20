#!/usr/bin/env bash
# release-github: the 'Release' step of action.yml.
#
# Creates the release with gh: every file in the directory, at the commit
# of the run, with GitHub's generated notes. Fails when the directory holds
# no file, and when the tag exists already: gh would publish on it and
# leave out --target.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
repository=${GH_REPO:?}         # owner/name, where the release goes
directory=${DIRECTORY:?}        # input `directory`: the assets
tag=${TAG:?}                    # input `tag`: the tag to create
title=${RELEASE_TITLE:-$tag}    # input `title`; the tag when empty
prerelease=${PRERELEASE:-false} # input `prerelease`: 'true' or 'false'
sha=${GITHUB_SHA:?}             # the commit of the run

# ── assets ──────────────────────────────────────────────────────────────────
# The directory's files, never a subdirectory.
assets=()
for file in "$directory"/*; do
  if [[ -f $file ]]; then assets+=("$file"); fi
done
if [[ ${#assets[@]} -eq 0 ]]; then
  echo "::error::$directory holds no files to release."
  exit 1
fi

# ── tag ─────────────────────────────────────────────────────────────────────
# A tag of the version must not exist yet, with or without a release.
if lookup=$(gh api "repos/$repository/git/ref/tags/$tag" 2>&1); then
  echo "::error::The tag $tag exists already."
  exit 1
elif [[ $lookup != *"HTTP 404"* ]]; then
  echo "::error::Could not check whether the tag $tag exists: $lookup"
  exit 1
fi

# ── release ─────────────────────────────────────────────────────────────────
# The tag, at the commit of the run, with the assets and generated notes.
flags=()
if [[ $prerelease == true ]]; then flags+=(--prerelease); fi

gh release create "$tag" "${assets[@]}" \
  --target "$sha" \
  --title "$title" \
  --generate-notes \
  "${flags[@]}"
