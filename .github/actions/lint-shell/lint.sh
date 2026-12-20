#!/usr/bin/env bash
# lint-shell: the 'Lint shell' step of action.yml, which hook.sh runs too.
#
# Lints every tracked shell script: *.sh, *.bash and *.bats, and any file
# whose shebang names sh, bash, dash or ksh. Uses .github/configs/.shellcheckrc
# when the repository has one.
set -euo pipefail
# bash 4.4 or newer: mapfile, and empty arrays under set -u. A Mac's own
# /bin/bash is 3.2.
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 404)); then
  echo "error: this needs bash 4.4 or newer, not $BASH_VERSION: on macOS, brew install bash" >&2
  exit 1
fi

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment and its arguments:
# what action.yml passes in through env:, or the hook's args.
exclude=${EXCLUDE:-}                 # input `exclude`: git pathspec globs to leave out, one per line
rcfile=.github/configs/.shellcheckrc # the repository's shellcheck config, when it has one
sarif=${SARIF:-}                     # where the findings go as SARIF too, for the Report step; none when empty
# The hook's args are globs to leave out too.
if [[ $# -gt 0 ]]; then exclude+=$'\n'$(printf '%s\n' "$@"); fi

# ── files ───────────────────────────────────────────────────────────────────
# Every tracked shell script, less what the globs leave out.
pathspecs=(.)
while IFS= read -r glob; do
  [[ -n $glob ]] && pathspecs+=(":(exclude,glob)$glob")
done <<< "$exclude"

scripts=()
while IFS= read -r -d '' file; do
  [[ -f $file ]] || continue
  case $file in
    *.sh | *.bash | *.bats) scripts+=("$file") ;;
    *)
      if grep -qE '^#!.*[/ ](sh|bash|dash|ksh)([[:space:]]|$)' <<< "$(head -n 1 "$file")"; then
        scripts+=("$file")
      fi
      ;;
  esac
done < <(git ls-files -z -- "${pathspecs[@]}")

if [[ ${#scripts[@]} -eq 0 ]]; then
  echo "No shell scripts to lint."
  exit 0
fi

# ── lint ────────────────────────────────────────────────────────────────────
# Warnings and errors only, as before: shellcheck's own default, style,
# fails on every note.
args=(--severity warning)
if [[ -f $rcfile ]]; then
  args+=(--rcfile "$rcfile")
fi

echo "Linting ${#scripts[@]} shell scripts."
status=0
shellcheck "${args[@]}" "${scripts[@]}" || status=$?
if [[ -z $sarif || $status -gt 1 ]]; then exit "$status"; fi

# ── SARIF ───────────────────────────────────────────────────────────────────
# The same lint again as JSON, turned into SARIF: one result per comment,
# rule SC<code> with its wiki page. shellcheck's error and warning stay as
# they are; info and style become note.
shellcheck "${args[@]}" --format json1 "${scripts[@]}" | jq '{
  version: "2.1.0",
  runs: [{
    tool: { driver: {
      name: "shellcheck",
      informationUri: "https://www.shellcheck.net",
      rules: ([.comments[].code] | unique | map({ id: "SC\(.)", helpUri: "https://www.shellcheck.net/wiki/SC\(.)" }))
    } },
    results: [.comments[] | {
      ruleId: "SC\(.code)",
      level: (if .level == "error" or .level == "warning" then .level else "note" end),
      message: { text: .message },
      locations: [{ physicalLocation: { artifactLocation: { uri: .file }, region: { startLine: .line } } }]
    }]
  }]
}' > "$sarif" || true
exit "$status"
