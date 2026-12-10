#!/usr/bin/env bash
# scan-images: the 'Scan images' step of action.yml.
#
# Every *.tar of the images' folder, each the output of `docker save`, in
# name order: the downloaded artifact on a runner, a folder of the machine's
# own before a commit. The repository's own .github/configs/image-scanner.yaml
# when it has one, otherwise the shared default in .github/configs, beside
# these actions. What fails the scan lives there too: fail-on-severity and
# only-fixed.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
images_dir=${IMAGES_DIR:?}           # folder holding the images, one *.tar each
tool=${TOOL:-grype}  # tool and version, for the line above its output; its name when unset

# ── helpers ─────────────────────────────────────────────────────────────────
# tool_start and tool_end, the lines around the tool's own output.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own .github/configs/<file>, otherwise the shared default.
config=.github/configs/image-scanner.yaml
if [ ! -f "$config" ]; then config="$action_path/../../configs/image-scanner.yaml"; fi
echo "Config: $config"

# ── reports ─────────────────────────────────────────────────────────────────
# Where the SARIF goes, one per image, set as the step's output before the
# scanner runs, so the Report step finds it on a failure too.
reports="$runner_temp/$(basename "$action_path").reports"
mkdir -p "$reports"
echo "reports=${reports}" >> "$github_output"

# ── images ──────────────────────────────────────────────────────────────────
# Every *.tar of the folder, sorted byte by byte so the order is the same on
# every machine. None is a failure: the artifact is not what the caller says
# it is. A machine's folder without any already failed the Prepare step.
mapfile -d '' -t images < <(find "$images_dir" -maxdepth 1 -type f -name '*.tar' -print0 2> /dev/null | LC_ALL=C sort -z)
if [ "${#images[@]}" -eq 0 ]; then
  echo "::error::the image artifact holds no *.tar: save each image with \`docker save -o <name>.tar <image>\`"
  exit 1
fi
echo "Images: ${#images[@]}"

# ── scan ────────────────────────────────────────────────────────────────────
# The vulnerability database once, then grype over each image with the
# update switched off, both with the config, which may move the database: a
# table in the log, images-<name>.sarif for the report, each finding's
# message led by its image so the report tells them apart. Every image is
# scanned, a failing one included; the step keeps the first failure's exit
# code.
status=0
tool_start "$tool"
grype --config "$config" db update
for image in "${images[@]}"; do
  name=$(basename "$image" .tar)
  echo "Image: ${name}.tar"
  code=0
  sarif="$reports/images-${name}.sarif"
  GRYPE_DB_AUTO_UPDATE=false grype --config "$config" -o table -o "sarif=$sarif" \
    "docker-archive:$image" || code=$?
  if [ -s "$sarif" ]; then
    jq --arg image "${name}.tar" '(.runs[]?.results[]?.message.text) |= ($image + ": " + (. // ""))' \
      "$sarif" > "$sarif.tmp" && mv "$sarif.tmp" "$sarif"
  fi
  if [ "$status" -eq 0 ]; then status=$code; fi
done
tool_end
exit "$status"
