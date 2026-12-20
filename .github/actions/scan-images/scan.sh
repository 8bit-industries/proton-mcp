#!/usr/bin/env bash
# scan-images: the 'Scan images' step of action.yml.
#
# Scans every *.tar in the artifact's folder with grype, each one whatever
# the one before found, and fails when any has a finding of medium
# severity or higher, or when there is none to scan. Uses
# .github/configs/.grype.yaml when the repository has one.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
grype=${GRYPE:?}                   # the grype executable download-grype installed
images_dir=${IMAGES_DIR:?}         # where the artifact was downloaded
config=.github/configs/.grype.yaml # the repository's grype config, when it has one
sarif=${SARIF:-}                   # a directory for each image's findings as SARIF, for the Report step; none when empty

# ── images ──────────────────────────────────────────────────────────────────
shopt -s nullglob
images=("$images_dir"/*.tar)
if [[ ${#images[@]} -eq 0 ]]; then
  echo "::error::the artifact holds no *.tar image to scan"
  exit 1
fi

# ── scan ────────────────────────────────────────────────────────────────────
# Each image in a group of the log, whatever the one before found.
args=(--output table --fail-on medium)
if [[ -f $config ]]; then args+=(--config "$config"); fi

failed=0
for image in "${images[@]}"; do
  echo "::group::${image##*/}"
  outputs=()
  if [[ -n $sarif ]]; then
    mkdir -p "$sarif"
    outputs=(--output "sarif=$sarif/$(basename "$image" .tar).sarif")
  fi
  if ! "$grype" "docker-archive:$image" "${args[@]}" "${outputs[@]}"; then
    echo "::error::${image##*/}: vulnerabilities of medium severity or higher"
    failed=1
  fi
  echo "::endgroup::"
done
exit "$failed"
