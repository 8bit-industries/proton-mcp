#!/usr/bin/env bash
# build-images: the 'Build images' step of action.yml.
#
# Every image Prepare checked, in the config's order: built from its
# context's Dockerfile for its platform, tagged, and saved with `docker save`
# to <name>.tar in the images' folder, which is emptied first: every *.tar
# in it is scanned, and on a machine an earlier build's are still there. On
# a runner the upload after this step takes the folder as the artifact.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
images=${IMAGES:?}                   # Prepare's file of the checked images, as JSON
images_dir=${IMAGES_DIR:?}           # folder the *.tar go to
tool=${TOOL:-docker}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── folder ──────────────────────────────────────────────────────────────────
# Only what this run builds.
mkdir -p "$images_dir"
find "$images_dir" -maxdepth 1 -type f -name '*.tar' -delete

# ── build ───────────────────────────────────────────────────────────────────
# One image after the other; the first that fails stops the step. The
# result, for the report, lists the tars written so far.
saved=()
result() {
  local joined="" tar
  for tar in "${saved[@]}"; do joined+="${joined:+ · }${tar}"; done
  echo "result=${joined}" >> "$github_output"
}
trap result EXIT
tool_start "$tool"
while IFS=$'\t' read -r name context tag platform; do
  echo "Image: ${name}.tar"
  docker build --platform "$platform" --tag "$tag" "$context"
  docker save --output "$images_dir/${name}.tar" "$tag"
  saved+=("${name}.tar")
done < <(jq -r '.[] | [.name, .context, .tag, .platform] | @tsv' "$images")
tool_end
