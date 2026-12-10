#!/usr/bin/env bash
# scan-secrets: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the scan was called with.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}     # this action's directory
runner_temp=${RUNNER_TEMP:?}            # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}        # file the step's outputs are appended to
input_paths=${PATHS?}                   # input `paths`: one per line, empty means the checkout
gitleaks_version=${GITLEAKS_VERSION:?}  # pinned gitleaks release
gitleaks_sha256=${GITLEAKS_SHA256:?}    # sha256 of its release asset
input_visibility=${VISIBILITY-}         # the event's repository visibility; empty off a runner
on_runner=${GITHUB_ACTIONS:-false}      # true on a runner, where an unknown visibility is warned about
# true: the scan reads what is staged too, after the history. Unset on a
# runner; the scan-secrets pre-commit hook sets it.
staged=${STAGED:-false}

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
  scanning="full git history"
elif [ "$count" -eq 1 ]; then
  scanning="history of 1 path"
else
  scanning="history of ${count} paths"
fi

# ── exclusions ──────────────────────────────────────────────────────────────
# What default.ignore beside this script and the repository's own
# .github/configs/secret-scanner.ignore leave out of the tracked files under
# the paths, for the heading; the globs, for scan.sh.
mapfile -d '' -t targets < "$paths"
prefix="$runner_temp/$(basename "$action_path")"
exclusions "$action_path/default.ignore" .github/configs/secret-scanner.ignore \
  "$prefix" "${targets[@]}"
mapfile -d '' -t globs < "$prefix.globs"

# ── commits ─────────────────────────────────────────────────────────────────
# Fails before any download when no commit touches the paths, less the
# exclusions: the scan was asked for, so finding nothing means its paths are
# wrong. Before a commit the staged changes are scanned too, and before a
# repository's first commit they are all there is.
commits=0
if git rev-parse -q --verify HEAD > /dev/null; then
  commits=$(git rev-list --count --all -- "${targets[@]}" "${globs[@]/#/:(exclude,glob)}")
fi
if [ "$commits" -eq 0 ] && [ "$staged" = true ]; then
  scanning="staged changes"
elif [ "$commits" -eq 0 ]; then
  echo "::error::no commit touches the paths: $(tr '\0' ' ' < "$paths")"
  exit 1
else
  if [ "$commits" -eq 1 ]; then scanning="${scanning} · 1 commit"; else scanning="${scanning} · ${commits} commits"; fi
  if [ "$staged" = true ]; then scanning="${scanning} · staged changes"; fi
fi

# ── repository ──────────────────────────────────────────────────────────────
# owner/name, from the checkout's origin remote, which a runner's checkout
# and a clone on a machine both have, for `gh` to look its visibility up.
# Only a GitHub remote: another host's owner/name says nothing about GitHub.
repository=$(git remote get-url origin 2> /dev/null || true)
repository=${repository%.git}
repository=${repository%/}
if [[ "$repository" =~ github\.com[:/]([^/:]+)/([^/:]+)$ ]]; then
  repository="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
else
  repository=""
fi

# ── visibility ──────────────────────────────────────────────────────────────
# public, private or internal, which picks the default config: from the
# event on a runner, otherwise from `gh` for the repository found above.
# Empty when neither knows, as on a machine without gh or offline: the scan
# then reads the private default, and on a runner says so. An empty
# GH_TOKEN, as off a runner, is unset so gh falls back to its own login.
visibility=${input_visibility}
if [ -z "${GH_TOKEN-}" ]; then unset GH_TOKEN; fi
if [ -z "$visibility" ] && [ -n "$repository" ] && command -v gh > /dev/null 2>&1; then
  visibility=$(gh repo view "$repository" --json visibility --jq .visibility 2> /dev/null || true)
fi
visibility=$(tr '[:upper:]' '[:lower:]' <<< "$visibility")
if [ -z "$visibility" ] && [ "$on_runner" = true ]; then
  echo "::warning::the repository's visibility is unknown, so the scan reads the private default: a public repository is not checked for private names"
fi

# The config the scan reads, as scan.sh picks it, for the heading: the
# repository's own secret-scanner.public.toml, which a repository about to
# go public copies, then its own secret-scanner.toml, then the org default,
# the public one in a public repository, which a Copy has as its
# secret-scanner.toml.
if own_config secret-scanner.public.toml; then
  config_info=$(mark .github/configs/secret-scanner.public.toml "(repository's own)")
elif own_config secret-scanner.toml; then
  config_info=$(mark .github/configs/secret-scanner.toml "(repository's own)")
elif [ "$visibility" = public ] && [ ! -f "$action_path/../../configs/secret-scanner.public.toml" ]; then
  config_info=$(mark .github/configs/secret-scanner.toml "(org default, public)")
elif [ "$visibility" = public ]; then
  config_info=$(mark .github/configs/secret-scanner.public.toml "(org default, public)")
else
  config_info=$(mark .github/configs/secret-scanner.toml "(org default)")
fi

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs, the configuration, the repository's
# own .ignore when it has one and what the exclusions skipped, and a blank
# line.
box "👾 8bit industries" "$(emoji "🤫") SECRET SCANNER" "gitleaks ${gitleaks_version} · ${scanning}"
inputs paths "$(mark_default "$(tr '\0' '\n' < "$paths")" "$default_paths")"
info config "$config_info" visibility "${visibility:-unknown}" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, the visibility the scan
# picks its config by, and for the report the tool and when the scan
# started.
echo "version=${gitleaks_version}" >> "$github_output"
echo "sha256=${gitleaks_sha256}" >> "$github_output"
echo "tool=gitleaks ${gitleaks_version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
echo "visibility=${visibility}" >> "$github_output"
