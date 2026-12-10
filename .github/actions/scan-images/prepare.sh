#!/usr/bin/env bash
# scan-images: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the scan was called with. It fails before any download when
# there is neither an artifact nor, on a machine, a folder that holds images.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
artifact=${ARTIFACT?}                # input `artifact`
grype_version=${GRYPE_VERSION:?}     # pinned grype release
grype_sha256=${GRYPE_SHA256:?}       # sha256 of its release asset
# The machine's own folder of images, which stands in for the artifact.
# Empty in this step on a runner; .github/scripts/run-action.sh passes it
# to every step with --env.
images_dir=${IMAGES_DIR:-}

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"

# ── artifact ────────────────────────────────────────────────────────────────
# None is a failure: job.scan.yaml runs this only with `images` on. A
# machine has no artifact: its folder of images is what is scanned.
if [ -z "$artifact" ] && [ -z "$images_dir" ]; then
  echo "::error::no image-artifact given, but the image scan is on"
  exit 1
fi
scanned="image ${artifact}"
found=()
if [ -n "$images_dir" ]; then
  # Nothing in it is a failure here, before the scanner is installed: a
  # runner only knows once the artifact is downloaded.
  if [ -z "$(find "$images_dir" -maxdepth 1 -type f -name '*.tar' -print -quit 2> /dev/null)" ]; then
    echo "::error::no *.tar in ${images_dir}: build the images into it first, each saved with \`docker save -o <name>.tar <image>\`"
    exit 1
  fi
  scanned="folder ${images_dir}"
  found=(images "$images_dir")
fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs and the configuration under it, and a
# blank line.
box "👾 8bit industries" "$(emoji "🐳") IMAGE SCANNER" "grype ${grype_version} · ${scanned}"
inputs artifact "$artifact"
info ${found[@]+"${found[@]}"} config "$(mark_config image-scanner.yaml)"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, and for the report the
# tool and when the scan started.
echo "version=${grype_version}" >> "$github_output"
echo "sha256=${grype_sha256}" >> "$github_output"
echo "tool=grype ${grype_version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
