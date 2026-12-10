#!/usr/bin/env bash
# scan-code: the 'Install rules' step of action.yml.
#
# opengrep ships no rules. opengrep-rules is the LGPL-2.1 snapshot of
# semgrep-rules from before Semgrep's licence change, fetched at a pinned
# commit: a commit id is its own checksum. Its licence carries the
# Commons Clause, which forbids selling the rules, not running them.
#
# The fetched rules stay as they are. The packs Prepare chose are copied
# from them, and the configuration Prepare read is applied to the copy, which
# is what the scan reads: the rules it removes are gone, the rules it
# excludes from files are told so, and every rule of the category security
# is an error, whatever its own severity and whatever the configuration.
set -euo pipefail

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: what action.yml
# passes in through env:, and the runner's own variables.
action_path=${GITHUB_ACTION_PATH:?}  # this action's directory
runner_temp=${RUNNER_TEMP:?}         # the runner's scratch directory
rules_commit=${RULES_COMMIT:?}       # opengrep-rules commit to fetch
# Where the fetched rules are kept: the scratch directory on a runner;
# beside the binary on a machine, where .github/scripts/run-action.sh passes
# a directory that is kept between runs, and shared by every repository.
rules="${INSTALL_DIR:-$runner_temp}/scan-code-rules"
# What Prepare left: the packs, the configuration as JSON, and each excluded
# rule's files, `<rule id>\t/<file>` a line. Where the copy the scan reads
# goes, as scan.sh reads it: this run's own.
packs="$runner_temp/scan-code.packs"
config="$runner_temp/scan-code.config.json"
excludes="$runner_temp/scan-code.excludes"
applied="$runner_temp/scan-code.rules"
config_name=.github/configs/code-scanner.yaml

# ── helpers ─────────────────────────────────────────────────────────────────
# yaml_json, which reads the rule files.
# shellcheck source=../../scripts/yaml.sh
. "$action_path/../../scripts/yaml.sh"

# ── git ─────────────────────────────────────────────────────────────────────
# The rules are a repository of their own, whatever a git hook hands down:
# its GIT_DIR, GIT_INDEX_FILE and the rest would override `git -C` and point
# at the repository being committed. The settings of `git -c` stay.
mapfile -t git_local < <(git rev-parse --local-env-vars | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)')
unset "${git_local[@]}" git_local

# ── fetch ───────────────────────────────────────────────────────────────────
# opengrep-rules at the pinned commit, checked to be that commit, in place
# of what another commit, or a change since, left there. Nothing to do when
# it is already there unchanged: on a machine, from an earlier run. A runner
# starts without it.
if [ -d "$rules/.git" ] \
  && [ "$(git -C "$rules" rev-parse HEAD 2> /dev/null)" = "$rules_commit" ] \
  && [ -z "$(git -C "$rules" status --porcelain 2> /dev/null)" ]; then
  echo "opengrep-rules ${rules_commit} is installed in ${rules}"
else
  # Fetched beside it and moved into place whole, so a scan of another
  # repository reading it at the same time never sees a tree half deleted.
  echo "::group::Install rules"
  mkdir -p "$(dirname "$rules")"
  fetched=$(mktemp -d "${rules}.fetch.XXXXXX")
  # Not left behind when the fetch fails.
  trap 'rm -rf "$fetched"' EXIT
  git init -q "$fetched"
  git -C "$fetched" fetch -q --depth 1 https://github.com/opengrep/opengrep-rules "$rules_commit"
  git -C "$fetched" -c advice.detachedHead=false checkout -q FETCH_HEAD
  test "$(git -C "$fetched" rev-parse HEAD)" = "$rules_commit"
  old=""
  if [ -e "$rules" ]; then
    old=$(mktemp -d "${rules}.old.XXXXXX")
    mv "$rules" "$old/" 2> /dev/null || true # another run's, moved already
  fi
  # -T: into its place, never into a folder another run has just moved
  # there, which this run then reads instead.
  if ! mv -T "$fetched" "$rules" 2> /dev/null; then
    echo "opengrep-rules was installed in ${rules} by another run meanwhile"
  fi
  if [ -n "$old" ]; then rm -rf "$old"; fi
  rm -rf "$fetched"
  trap - EXIT
  echo "::endgroup::"
fi

# ── the configuration's rules ───────────────────────────────────────────────
# Every rule the configuration names is one of opengrep-rules at the pinned
# commit, in any pack, loaded or not: a rule removed or renamed upstream
# fails here, rather than the configuration doing nothing without a word. A
# rule's id is its file's directory, dotted, then its own id, as opengrep
# names it.
names_a_rule() {
  local id=$1 dir name files
  dir="$rules/$(printf '%s' "${id%.*}" | tr . /)"
  name=${id##*.}
  [ "$id" != "$name" ] && [ -d "$dir" ] || return 1
  mapfile -d '' -t files < <(find "$dir" -maxdepth 1 -type f \( -name '*.yaml' -o -name '*.yml' \) ! -name '*.test.*' -print0)
  [ "${#files[@]}" -gt 0 ] || return 1
  # One grep over every file, so a match in any of them answers.
  grep -qE "^[[:space:]]*-?[[:space:]]*id:[[:space:]]*[\"']?${name}[\"']?[[:space:]]*$" -- "${files[@]}"
}
missing=0
while IFS=$'\t' read -r key id; do
  if ! names_a_rule "$id"; then
    echo "::error file=${config_name}::${key}: ${id} names no rule of opengrep-rules ${rules_commit}"
    missing=1
  fi
done < <(jq -r '(.remove | keys[] | ["remove", .]), (.exclude | keys[] | ["exclude", .]) | @tsv' "$config")
if [ "$missing" -ne 0 ]; then exit 1; fi

# ── the copy ────────────────────────────────────────────────────────────────
# The packs Prepare chose, copied whole, so a pack's other files (the test
# targets beside its rules) stay where opengrep expects them.
rm -rf "$applied"
mkdir -p "$applied"
while IFS= read -r pack; do
  cp -R "$rules/$pack" "$applied/$pack"
done < "$packs"

# ── applied ─────────────────────────────────────────────────────────────────
# Every rule file of the copy, read in one call, changed in one jq program,
# and only the files that changed written back: as JSON, which YAML holds
# and opengrep reads. A file left with no rule is removed. Each rule in turn:
#   - removed, when the configuration removes it;
#   - excluded from the files Prepare found for it, added to its own
#     `paths: exclude`;
#   - an error, when its category is security. Always: no configuration
#     changes that.
mapfile -d '' -t files < <(cd "$applied" && find . -type f \( -name '*.yaml' -o -name '*.yml' \) ! -name '*.test.*' -print0 | sort -z)
removed=0 narrowed=0 raised=0
if [ "${#files[@]}" -gt 0 ]; then
  documents="$runner_temp/scan-code.rules.json"
  (cd "$applied" && yaml_json "${files[@]}") > "$documents"
  if [ "$(jq length "$documents")" -ne "${#files[@]}" ]; then
    echo "::error::a rule file of opengrep-rules holds more than one document"
    exit 1
  fi
  changes="$runner_temp/scan-code.rules.changes"
  printf '%s\0' "${files[@]}" | jq -Rs 'split("\u0000")[:-1]' > "$runner_temp/scan-code.rules.files"
  jq -Rn '[inputs | split("\t") | select(length == 2)] | group_by(.[0]) | map({key: .[0][0], value: map(.[1])}) | from_entries' \
    < "$excludes" > "$runner_temp/scan-code.rules.excludes"
  jq -r --slurpfile files "$runner_temp/scan-code.rules.files" \
    --slurpfile config "$config" --slurpfile excludes "$runner_temp/scan-code.rules.excludes" '
    $files[0] as $files | $config[0].remove as $remove | $excludes[0] as $exclude
    | to_entries[]
    | ($files[.key] | ltrimstr("./")) as $file
    | ($file | split("/")[:-1] | join(".")) as $dir
    | select(.value | type == "object" and has("rules"))
    | .value as $before
    | ($before | .rules |= [ .[]?
        | ("\($dir).\(.id)") as $id
        | select($remove[$id] == null)
        | if $exclude[$id] then .paths.exclude = ((.paths.exclude // []) + $exclude[$id]) else . end
        | if .metadata.category == "security" then .severity = "ERROR" else . end
      ]) as $after
    | select($after != $before)
    | $file,
      (if ($after.rules | length) == 0 then "-" else ($after | tojson) end),
      ([ ([$before.rules[]? | "\($dir).\(.id)" | select($remove[.] != null)] | length),
         ([$before.rules[]? | "\($dir).\(.id)" | select($exclude[.] != null)] | length),
         ([$before.rules[]? | select(.metadata.category == "security" and .severity != "ERROR")
           | "\($dir).\(.id)" | select($remove[.] == null)] | length)
       ] | map(tostring) | join(" "))' "$documents" > "$changes"
  # Three lines a changed file: its path, its rules as one line of JSON (or
  # - for none left), and how many rules it removed, narrowed and raised.
  while IFS= read -r file && IFS= read -r rule_file && IFS=' ' read -r r n s; do
    if [ "$rule_file" = - ]; then
      rm -f "$applied/$file"
    else
      printf '%s\n' "$rule_file" > "$applied/$file"
    fi
    removed=$((removed + r)) narrowed=$((narrowed + n)) raised=$((raised + s))
  done < "$changes"
fi
echo "Rules of the packs loaded: ${removed} removed, ${narrowed} narrowed, ${raised} raised to errors"
