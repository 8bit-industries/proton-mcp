#!/usr/bin/env bash
# build-images: the 'Prepare' step of action.yml.
#
# Reads the repository's .github/configs/image-builder.yaml and checks it,
# so the build starts only from a config that is right: fails, naming every
# mistake at once, when the file is missing, lists no images, or an image
# has no name, context or tag, a context without a Dockerfile, a platform
# that is not os/arch, or the name of another; and when Docker is missing.
# Writes the images, as JSON, to a file the Build images step reads.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: the runner's own
# variables.
runner_temp=${RUNNER_TEMP:?}      # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}  # file the step's outputs are appended to

# ── config ──────────────────────────────────────────────────────────────────
# The repository's own, always: which images it has is no default. Read as
# JSON with either yq: mikefarah's, which the runners have, or the Python one.
config=.github/configs/image-builder.yaml
if [[ ! -f $config ]]; then
  echo "::error file=${config}::no ${config}: list the images to build there, each with its name, context and tag"
  exit 1
fi
if [[ $(yq --version 2>&1) == *mikefarah* ]]; then
  read_yaml=(yq -o=json '.')
else
  read_yaml=(yq '.')
fi
if ! document=$("${read_yaml[@]}" "$config"); then
  echo "::error file=${config}::cannot read ${config}: it is not YAML"
  exit 1
fi
if ! images=$(jq -ce '.images | select(type == "array" and length > 0)' <<< "$document"); then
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
  case $context in
    /* | -* | .. | ../* | */../* | */..) wrong+=("image ${name}: context ${context} is not a folder of the checkout") ;;
    *) [[ -f $context/Dockerfile ]] || wrong+=("image ${name}: no Dockerfile in ${context}") ;;
  esac
done < <(jq -r '.[] | objects | select((.context // "") != "") | [(.name // "?" | tostring), (.context | tostring)] | @tsv' <<< "$images")
if ! command -v docker > /dev/null; then wrong+=("no docker on the PATH"); fi
if [[ ${#wrong[@]} -gt 0 ]]; then
  for line in "${wrong[@]}"; do echo "::error file=${config}::${line}"; done
  exit 1
fi

# ── outputs ─────────────────────────────────────────────────────────────────
# The images, checked, in a file of their own for the Build images step.
list="$runner_temp/build-images.images.json"
printf '%s\n' "$images" > "$list"
jq -r '.[] | "\(.name).tar ← \(.context) (\(.platform))"' <<< "$images"
echo "images=${list}" >> "$github_output"
