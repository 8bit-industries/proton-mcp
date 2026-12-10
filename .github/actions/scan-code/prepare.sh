#!/usr/bin/env bash
# scan-code: the 'Prepare' step of action.yml.
#
# First, so the heading is the first thing in the log: it draws it, under
# it the inputs the scan was called with.
#
# The rule packs: those given as `languages`, or the ones the tracked
# files under `paths` need, less those the exclusions leave out. Loading all
# twenty takes about 80 s; terraform and generic alone, about 35.
#
# The configuration, .github/configs/code-scanner.yaml: read, checked and
# handed to the Install rules step as JSON, each excluded rule's globs
# turned into the tracked files they match.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}     # this action's directory
runner_temp=${RUNNER_TEMP:?}            # the runner's scratch directory
github_output=${GITHUB_OUTPUT:?}        # file the step's outputs are appended to
input_paths=${PATHS?}                   # input `paths`: one per line, empty means the checkout
input_languages=${LANGUAGES?}           # input `languages`: empty means detect them
opengrep_version=${OPENGREP_VERSION:?}  # pinned opengrep release
opengrep_sha256=${OPENGREP_SHA256:?}    # sha256 of its release asset

# ── defaults ────────────────────────────────────────────────────────────────
# What an empty input means: the same as its `default:` in action.yml, which
# prepare.bats holds it to. A value equal to it is marked in the heading.
default_paths=.
default_languages=""

# ── helpers ─────────────────────────────────────────────────────────────────
# box and inputs, which draw the heading. LC_ALL is set first, for the whole
# script: ${#…} then counts characters, not bytes, and the rule packs sort
# the same on every runner.
export LC_ALL=C.UTF-8
# shellcheck source=../../scripts/box.sh
. "$action_path/../../scripts/box.sh"
# shellcheck source=../../scripts/exclusions.sh
. "$action_path/../../scripts/exclusions.sh"
# shellcheck source=../../scripts/yaml.sh
. "$action_path/../../scripts/yaml.sh"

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

# ── files ───────────────────────────────────────────────────────────────────
# The tracked files under the paths, split by default.ignore beside this
# script (opengrep's own list of what it skips) and the repository's own
# .github/configs/code-scanner.ignore, for the rule packs below and for
# scan.sh. Fails before any download when none is left: the scan was asked
# for, so finding nothing means its paths are wrong.
mapfile -d '' -t targets < "$paths"
prefix="$runner_temp/$(basename "$action_path")"
exclusions "$action_path/default.ignore" .github/configs/code-scanner.ignore \
  "$prefix" "${targets[@]}"
if [ ! -s "$prefix.included" ]; then
  echo "::error::no tracked file under the paths that the exclusions leave in: $(tr '\0' ' ' < "$paths")"
  exit 1
fi

# ── rule packs ──────────────────────────────────────────────────────────────
# The packs given as `languages`, or detected from the extensions of
# the files git tracks under the paths that the exclusions leave in, plus
# yaml and generic.
known=" bash c csharp dockerfile generic go html java javascript json kotlin php python ruby rust scala swift terraform typescript yaml "
declare -A packs=()
read -ra requested <<< "$(printf '%s' "$input_languages" | tr ',\n\t' '   ')"
if [ "${#requested[@]}" -gt 0 ]; then
  for pack in "${requested[@]}"; do
    case "$known" in
      *" $pack "*) packs[$pack]=1 ;;
      *) echo "::error::unknown language '${pack}', expected one of:${known}"; exit 1 ;;
    esac
  done
else
  packs[yaml]=1
  packs[generic]=1
  while IFS= read -r -d '' file; do
    name="${file##*/}"
    case "$name" in
      Dockerfile | Dockerfile.* | Containerfile | *.dockerfile) packs[dockerfile]=1 ;;
      *.sh | *.bash) packs[bash]=1 ;;
      *.c | *.h) packs[c]=1 ;;
      *.cs | *.cshtml) packs[csharp]=1 ;;
      *.go) packs[go]=1 ;;
      *.html | *.htm) packs[html]=1 ;;
      *.java | *.jsp) packs[java]=1 ;;
      *.js | *.jsx | *.mjs | *.cjs) packs[javascript]=1 ;;
      *.json) packs[json]=1 ;;
      *.kt | *.kts) packs[kotlin]=1 ;;
      *.php) packs[php]=1 ;;
      *.py) packs[python]=1 ;;
      *.rb | *.erb) packs[ruby]=1 ;;
      *.rs) packs[rust]=1 ;;
      *.scala | *.sbt) packs[scala]=1 ;;
      *.swift) packs[swift]=1 ;;
      *.tf | *.tfvars | *.hcl) packs[terraform]=1 ;;
      *.ts | *.tsx | *.mts | *.cts) packs[typescript]=1 ;;
    esac
  done < "$prefix.included"
fi

printf '%s\n' "${!packs[@]}" | sort > "$runner_temp/scan-code.packs"

# ── configuration ───────────────────────────────────────────────────────────
# The repository's own .github/configs/code-scanner.yaml, or the org default
# beside the actions, by the test the heading marks it with. Read as JSON for
# the Install rules step, which applies it to the packs, and checked here,
# before anything is downloaded: `remove` and `exclude` only, each rule with
# its reason. Nothing else is taken, so no key can keep a security rule from
# being an error.
if own_config code-scanner.yaml; then
  config=.github/configs/code-scanner.yaml
else
  config="$action_path/../../configs/code-scanner.yaml"
fi
config_name=.github/configs/code-scanner.yaml
if ! documents=$(yaml_json "$config" 2> /dev/null); then
  echo "::error file=${config_name}::not YAML"
  exit 1
fi
if [ "$(jq length <<< "$documents")" -gt 1 ]; then
  echo "::error file=${config_name}::more than one YAML document: a configuration is one"
  exit 1
fi
problems=$(jq -r --arg q "'" '
  (.[0] // {}) as $c
  | if ($c | type) != "object" then "holds no mapping"
    else
      ( ($c | keys[] | select(. != "remove" and . != "exclude")
          | "unknown key \($q)\(.)\($q): a configuration holds remove and exclude only, and every security rule stays an error"),
        ($c.remove // {} | if type != "object" then "remove: not a mapping of rule ids to reasons"
          else to_entries[] | select((.value | type) != "string" or .value == "")
            | "remove: \(.key) has no reason" end),
        ($c.exclude // {} | if type != "object" then "exclude: not a mapping of rule ids"
          else to_entries[]
            | .key as $id | .value
            | if type != "object" then "exclude: \($id) is not a mapping of reason and paths"
              else
                ( keys[] | select(. != "reason" and . != "paths") | "exclude: \($id) has an unknown key \($q)\(.)\($q)" ),
                ( select((.reason | type) != "string" or .reason == "") | "exclude: \($id) has no reason" ),
                ( select((.paths | type) != "array" or (.paths | length) == 0
                    or any(.paths[]; type != "string" or . == ""))
                  | "exclude: \($id) has no paths, a list of git globs" )
              end end)
      )
    end' <<< "$documents")
if [ -n "$problems" ]; then
  while IFS= read -r problem; do echo "::error file=${config_name}::${problem}"; done <<< "$problems"
  exit 1
fi
jq -c '.[0] // {} | {remove: (.remove // {}), exclude: (.exclude // {})}' <<< "$documents" \
  > "$runner_temp/scan-code.config.json"

# Each excluded rule's globs, as the tracked files they match: git splits
# them, as it does the exclusions, and opengrep is handed the files, each
# anchored to the root with a character it would read as a pattern written
# as `?`, as scan.sh writes .semgrepignore. A glob that matches nothing
# leaves the rule as it is.
declare -A narrowed=()
narrowed_files=0
: > "$runner_temp/scan-code.excludes"
while IFS=$'\t' read -r id glob; do
  if ! git ls-files -- ":(glob)${glob}" > /dev/null 2>&1; then
    echo "::error file=${config_name}::exclude: ${id}: not a git glob relative to the repository: '${glob}'"
    exit 1
  fi
  while IFS= read -r -d '' file; do
    printf '%s\t/%s\n' "$id" "$(printf '%s' "$file" | sed 's/[][*?\\]/?/g')" >> "$runner_temp/scan-code.excludes"
    narrowed[$id]=1
    narrowed_files=$((narrowed_files + 1))
  done < <(git ls-files -z -- ":(glob)${glob}")
done < <(jq -r '.exclude | to_entries[] | .key as $id | .value.paths[] | [$id, .] | @tsv' \
  "$runner_temp/scan-code.config.json")
mapfile -t removed < <(jq -r '.remove | keys[]' "$runner_temp/scan-code.config.json")

# ── heading ─────────────────────────────────────────────────────────────────
# The 8bit industries box, the inputs, the configuration and what it
# removes and narrows, the rule packs, the repository's own .ignore when it
# has one and what the exclusions skipped, and a blank line. Empty
# `languages` reads as what it does.
n=$(wc -l < "$runner_temp/scan-code.packs")
if [ "$n" -eq 1 ]; then scanning="${scanning} · 1 rule pack"; else scanning="${scanning} · ${n} rule packs"; fi
if [ "${#requested[@]}" -gt 0 ]; then how=given; else how=detected; fi
packs_list="$(paste -sd ' ' "$runner_temp/scan-code.packs") (${how})"
box "👾 8bit industries" "$(emoji "🐛") CODE SCANNER" "opengrep ${opengrep_version} · ${scanning}"
languages=${input_languages:-detect}
if [ "$input_languages" = "$default_languages" ]; then languages=$(mark "$languages" "(default)"); fi
inputs paths "$(mark_default "$(tr '\0' '\n' < "$paths")" "$default_paths")" languages "$languages"
config_info=(config "$(mark_config code-scanner.yaml)")
if [ "${#removed[@]}" -gt 0 ]; then
  if [ "${#removed[@]}" -eq 1 ]; then rest="1 rule"; else rest="${#removed[@]} rules"; fi
  printf -v list '%s, ' "${removed[@]}"
  config_info+=("! removed" "${rest}: ${list%, }")
fi
if [ "${#narrowed[@]}" -gt 0 ]; then
  if [ "${#narrowed[@]}" -eq 1 ]; then rest="1 rule"; else rest="${#narrowed[@]} rules"; fi
  if [ "$narrowed_files" -eq 1 ]; then files_word="1 file"; else files_word="${narrowed_files} files"; fi
  mapfile -t narrowed_ids < <(printf '%s\n' "${!narrowed[@]}" | sort)
  printf -v list '%s, ' "${narrowed_ids[@]}"
  config_info+=("! narrowed" "${rest} on ${files_word}: ${list%, }")
fi
info "${config_info[@]}" "rule packs" "$packs_list" "${exclusions_info[@]}"
echo # a blank line closes the heading

# ── outputs ─────────────────────────────────────────────────────────────────
# For the later steps: the release to install, and for the report the
# tool and when the scan started.
echo "version=${opengrep_version}" >> "$github_output"
echo "sha256=${opengrep_sha256}" >> "$github_output"
echo "tool=opengrep ${opengrep_version}" >> "$github_output"
echo "started-at=$(date +%s)" >> "$github_output"
