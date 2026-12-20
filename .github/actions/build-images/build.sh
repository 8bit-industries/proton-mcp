#!/usr/bin/env bash
# build-images: the 'Build images' step of action.yml.
#
# Every image Prepare checked, in the config's order: built from its
# context's Dockerfile for its platform, tagged, and saved with `docker save`
# to <name>.tar in the images' folder, which the upload after this step
# takes as the artifact. Fails at the first image whose build or save fails.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:.
images=${IMAGES:?}          # Prepare's file of the checked images, as JSON
images_dir=${IMAGES_DIR:?}  # folder the *.tar go to

# ── build ───────────────────────────────────────────────────────────────────
# One image after the other, each in a group of the log of its own.
mkdir -p "$images_dir"
while IFS=$'\t' read -r name context tag platform; do
  echo "::group::${name}.tar ← ${context}"
  docker build --platform "$platform" --tag "$tag" "$context"
  docker save --output "$images_dir/${name}.tar" "$tag"
  echo "::endgroup::"
done < <(jq -r '.[] | [.name, .context, .tag, .platform] | @tsv' "$images")
