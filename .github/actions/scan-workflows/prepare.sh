#!/usr/bin/env bash
# scan-workflows: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the scan was called with.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}     # file the step's outputs are appended to
input_paths=${PATHS?}                # input `paths`: one per line, empty means the checkout
zizmor_version=${ZIZMOR_VERSION:?}   # pinned zizmor release
zizmor_sha256=${ZIZMOR_SHA256:?}     # sha256 of its release asset
token_given=${TOKEN_GIVEN:?}         # input `github-token`, never its value: default (the job's own), given, none, or gh on a machine

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading, and exclusions, which leaves out
# what the .ignore files match.
export LC_ALL=C.UTF-8 # ${#…} counts characters, not bytes
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"

# ── paths ───────────────────────────────────────────────────────────────────
# Input `paths`, trimmed, NUL-separated into a file for scan.sh; the
# checkout when none is given. Counted for the heading.
paths="$runner_temp/$(basename "$action_path").paths"
: > "$paths"
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  if [ -n "$line" ]; then printf '%s\0' "$line" >> "$paths"; fi
done <<< "$input_paths"
if [ ! -s "$paths" ]; then printf '%s\0' "$default_paths" > "$paths"; fi
count=$(tr -cd '\0' < "$paths" | wc -c)
if [ "$(tr -d '\0' < "$paths")" = . ] || [ "$(tr -d '\0' < "$paths")" = ./ ]; then
  scanning="scanning whole repository"
elif [ "$count" -eq 1 ]; then
  scanning="scanning 1 path"
else
  scanning="scanning ${count} paths"
fi

# ── exclusions ──────────────────────────────────────────────────────────────
# The tracked files under the paths, less what default.ignore beside this
# script and the repository's own .github/configs/workflow-scanner.ignore
# match.
mapfile -d '' -t targets < "$paths"
prefix="$runner_temp/$(basename "$action_path")"
exclusions "$action_path/default.ignore" .github/configs/workflow-scanner.ignore \
  "$prefix" "${targets[@]}"

# ── files ───────────────────────────────────────────────────────────────────
# Of those, the files zizmor collects from a directory: a workflow, an
# action.yml, a .github/dependabot.yml, a pre-commit config or hooks file;
# and a YAML file named as a path itself. NUL-separated into a file for
# scan.sh, which hands zizmor these files and no directory. None fails
# before any download: the scan was asked for, so finding nothing means its
# paths are wrong.
files="$prefix.files"
: > "$files"
found=0
while IFS= read -r -d '' file; do
  named=false
  for target in "${targets[@]}"; do
    if [ "$file" = "${target#./}" ]; then named=true; fi
  done
  case "$file" in
    .github/workflows/*.yml | .github/workflows/*.yaml | */.github/workflows/*.yml | */.github/workflows/*.yaml \
      | action.yml | action.yaml | */action.yml | */action.yaml \
      | .github/dependabot.yml | .github/dependabot.yaml | */.github/dependabot.yml | */.github/dependabot.yaml \
      | .pre-commit-config.yaml | .pre-commit-config.yml | */.pre-commit-config.yaml | */.pre-commit-config.yml \
      | .pre-commit-hooks.yaml | */.pre-commit-hooks.yaml) ;;
    *.yml | *.yaml) if [ "$named" = false ]; then continue; fi ;;
    *) continue ;;
  esac
  printf '%s\0' "$file" >> "$files"
  found=$((found + 1))
done < "$prefix.included"
if [ "$found" -eq 0 ]; then
  echo "::error::no workflow or action under the paths: $(tr '\0' ' ' < "$paths")"
  exit 1
fi
if [ "$found" -eq 1 ]; then scanning="${scanning} · 1 file"; else scanning="${scanning} · ${found} files"; fi

# ── token ───────────────────────────────────────────────────────────────────
# Input `github-token` is named in the heading for whose it is, and never
# shown: this step is not given it. The job's own is the input's default.
case "$token_given" in
  default) token=$(mark "the job's own" "(default)") ;;
  given) token="one the caller gave" ;;
  none) token="none" ;;
  gh) token="the gh CLI's login" ;;
  # Not shown: handed the input itself by mistake, it would be the token.
  *) echo "::error::TOKEN_GIVEN must be default, given, none or gh; what it holds instead is not shown"; exit 2 ;;
esac

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs, the configuration, the repository's
# own .ignore when it has one and what the exclusions skipped, and a blank
# line.
box "👾 8bit industries" "$(emoji "📜") WORKFLOW SCANNER" "zizmor ${zizmor_version} · ${scanning}"
inputs github-token "$token" paths "$(mark_default "$(tr '\0' '\n' < "$paths")" "$default_paths")"
info config "$(mark_config workflow-scanner.yaml)" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, and for the report the
# tool and when the scan started.
echo "version=${zizmor_version}" >> "$github_output"
echo "sha256=${zizmor_sha256}" >> "$github_output"
echo "tool=zizmor ${zizmor_version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
