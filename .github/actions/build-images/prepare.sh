#!/usr/bin/env bash
# build-images: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the input the build was called with and the images it builds. It reads
# the repository's .github/configs/image-builder.yaml and fails, naming
# every mistake, before anything is built.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
artifact=${ARTIFACT?}                # input `artifact`
# The machine's own folder for the images, in place of the artifact. Empty
# in this step on a runner; .github/scripts/run-action.sh passes it to every
# step with --env.
images_dir=${IMAGES_DIR:-}

# ── helpers ─────────────────────────────────────────────────────────────────
# box, inputs and info, which draw the heading; yaml_json, which reads the
# config.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/yaml.sh
. "$action_path/../../scripts/yaml.sh"

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own, always: which images it has is no org default.
config=.github/configs/image-builder.yaml
if [ ! -f "$config" ]; then
  echo "::error file=${config}::no ${config}: list the images to build there, each with its name, context and tag"
  exit 1
fi
if ! documents=$(yaml_json "$config"); then
  echo "::error file=${config}::cannot read ${config}: it is not YAML, or yq is not installed"
  exit 1
fi
if ! images=$(jq -ce '.[0].images | select(type == "array" and length > 0)' <<< "$documents"); then
  echo "::error file=${config}::${config} lists no images: an \`images:\` list, each with its name, context and tag"
  exit 1
fi

# ── checks ──────────────────────────────────────────────────────────────────
# Every mistake at once, each naming its image. A name becomes <name>.tar, so
# it is a file name of lower case, digits, dots, dashes and underscores. The
# context is a folder of the checkout with a Dockerfile; the platform is
# os/arch, linux/amd64 when none is given.
images=$(jq -c 'map(if type == "object" then .platform //= "linux/amd64" else . end)' <<< "$images")
mapfile -t wrong < <(jq -r '
  to_entries[] | .key as $i | .value as $image
  | (if ($image | type) == "object" then $image.name // "" | tostring else "" end) as $name
  | (if $name == "" then "image \($i + 1)" else "image \($name)" end) as $what
  | (if ($image | type) != "object" then "\($what): not a map of name, context and tag"
     else
       (if $name == "" then "\($what): no name"
        elif ($name | test("^[a-z0-9][a-z0-9._-]*$") | not) then "\($what): its name is not lower case, digits, dots, dashes and underscores"
        else empty end),
       (if ($image.context // "" | tostring) == "" then "\($what): no context" else empty end),
       (if ($image.tag // "" | tostring) == "" then "\($what): no tag" else empty end),
       (if ($image.platform | tostring | test("^[a-z0-9]+/[a-z0-9]+(/[a-z0-9]+)?$") | not) then "\($what): platform \($image.platform) is not os/arch" else empty end)
     end)' <<< "$images")
mapfile -t twice < <(jq -r '[.[] | objects | .name // empty | tostring] | group_by(.)[] | select(length > 1) | .[0]' <<< "$images")
for name in "${twice[@]}"; do wrong+=("image ${name}: listed twice, and both would be ${name}.tar"); done
while IFS=$'\t' read -r name context; do
  case "$context" in
    /* | -* | .. | ../* | */../* | */..) wrong+=("image ${name}: context ${context} is not a folder of the checkout") ;;
    *) [ -f "$context/Dockerfile" ] || wrong+=("image ${name}: no Dockerfile in ${context}") ;;
  esac
done < <(jq -r '.[] | objects | select((.context // "") != "") | [(.name // "?" | tostring), (.context | tostring)] | @tsv' <<< "$images")
if ! command -v docker > /dev/null; then wrong+=("no docker on the PATH"); fi
if [ "${#wrong[@]}" -gt 0 ]; then
  for line in "${wrong[@]}"; do echo "::error file=${config}::${line}"; done
  exit 1
fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the input, the images and the config under it,
# and a blank line.
version=$(docker version --format '{{.Client.Version}}' 2> /dev/null || echo unknown)
count=$(jq length <<< "$images")
built="artifact ${artifact}"
found=()
if [ -n "$images_dir" ]; then
  built="folder ${images_dir}"
  found=(folder "$images_dir")
fi
box "👾 8bit industries" "$(emoji "🐳") IMAGE BUILDER" "docker ${version} · ${count} image$([ "$count" -eq 1 ] || echo s) · ${built}"
inputs artifact "$(mark_default "$artifact" images)"
info ${found[@]+"${found[@]}"} images "$(jq -r 'map("\(.name).tar ← \(.context)") | join("\n")' <<< "$images")" \
  config "$(mark "$config" "(repository's own)")"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the images, checked, in a file of their own, and for
# the report the tool and when the build started.
list="$runner_temp/$(basename "$action_path").images.json"
printf '%s\n' "$images" > "$list"
echo "images=${list}" >> "$github_output"
echo "tool=docker ${version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
