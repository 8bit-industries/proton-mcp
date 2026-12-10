# shellcheck shell=bash
# Copy of the 8bit-industries shared script yaml.sh; change the source and copy it again.
# YAML read as JSON, for jq. Sourced by the steps that read a YAML file of
# their own: scan-code's Prepare (the repository's configuration) and its
# Install rules step (the rule packs).
#
# yq does the reading, whichever of the two is installed: the Go one, as on
# a runner, or the Python one, a jq wrapper, as on many machines. Both read
# every file in one call, so a pack of hundreds of rule files is read in
# well under a second.
#
# yaml_json <file>...: the documents of the files, in order, as one JSON
# array on stdout, compact: one element per document, so a file of one
# document is one element. An empty file is null.
yaml_json() {
  if yq --version 2>&1 | grep -q mikefarah; then
    yq eval-all --output-format=json --indent=0 '[.]' "$@"
  else
    yq --compact-output --slurp . "$@"
  fi
}
