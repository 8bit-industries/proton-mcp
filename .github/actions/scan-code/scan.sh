#!/usr/bin/env bash
# scan-code: the 'Scan code' step of action.yml, and its pre-commit hook.
#
# Scans the repository with the security rules of opengrep-rules for each
# language it holds, plus the repository's own rules in
# .github/configs/opengrep/. Fails on any finding. opengrep itself reads the
# repository's .semgrepignore, or its built-in one when there is none.
set -euo pipefail
# bash 4.4 or newer: mapfile, and empty arrays under set -u. A Mac's own
# /bin/bash is 3.2.
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 404)); then
  echo "error: this needs bash 4.4 or newer, not $BASH_VERSION: on macOS, brew install bash" >&2
  exit 1
fi

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment: the runner's own
# variables, and the pins, which a test may change.
rules_commit=${RULES_COMMIT:-f1d2b562b414783763fd02a6ed2736eaed622efa} # opengrep/opengrep-rules, pinned
own_rules=.github/configs/opengrep                                     # the repository's own rules
sarif=${SARIF:-}                                                       # where a copy of the findings goes as SARIF, for the Report step; none when empty
# The runner's scratch directory, or a folder of its own on a machine.
if [[ -n ${RUNNER_TEMP:-} ]]; then
  temp=$RUNNER_TEMP
else
  temp=$(mktemp -d)
  trap 'rm -rf "$temp"' EXIT
fi

if ! command -v opengrep > /dev/null; then
  echo "::error::opengrep is not installed: https://github.com/opengrep/opengrep#installation"
  exit 1
fi

# ── packs ───────────────────────────────────────────────────────────────────
# The rule pack of each language the repository holds.

# pack_of <extension>: the rule pack of a file extension; nothing for one
# opengrep-rules has none for.
pack_of() {
  case $1 in
    sh | bash) echo bash ;;
    c | h) echo c ;;
    cs | cshtml) echo csharp ;;
    Dockerfile | dockerfile | Containerfile) echo dockerfile ;;
    erb) echo ruby ;;
    ex | exs) echo elixir ;;
    go) echo go ;;
    html | htm) echo html ;;
    java | jsp) echo java ;;
    js | jsx | mjs | cjs) echo javascript ;;
    json) echo json ;;
    kt | kts) echo kotlin ;;
    php) echo php ;;
    py) echo python ;;
    rb) echo ruby ;;
    rs) echo rust ;;
    scala | sbt) echo scala ;;
    sol) echo solidity ;;
    swift) echo swift ;;
    tf | tfvars | hcl) echo terraform ;;
    # The javascript rules cover TypeScript too.
    ts | tsx | mts | cts) echo typescript; echo javascript ;;
    yml | yaml) echo yaml ;;
  esac
}

# A file without an extension counts by its shebang, as lint-shell does.
mapfile -t packs < <(
  git ls-files | while IFS= read -r file; do
    name=${file##*/}
    case $name in
      Dockerfile* | Containerfile*) pack_of Dockerfile ;;
      *.*) pack_of "${name##*.}" ;;
      *)
        if [[ -f $file ]] && grep -qE '^#!.*[/ ](sh|bash|dash|ksh)([[:space:]]|$)' <<< "$(head -n 1 "$file")"; then
          pack_of sh
        fi
        ;;
    esac
  done | sort -u
)
# generic: nginx, secrets and the other rules of no single language.
packs+=(generic)

# ── rules ───────────────────────────────────────────────────────────────────
# opengrep-rules at the pinned commit, then only the security rules of each
# pack, without their test files.
rules="$temp/opengrep-rules"
mkdir -p "$rules"
curl -fsSL "https://codeload.github.com/opengrep/opengrep-rules/tar.gz/$rules_commit" \
  | tar -xz -C "$rules" --strip-components=1

selected="$temp/opengrep-security"
mkdir -p "$selected"
for pack in "${packs[@]}"; do
  [[ -d "$rules/$pack" ]] || continue
  # Each rule at its path under the pack, with a portable cp: macOS has no
  # `cp --parents`. A copy that fails fails the scan.
  (cd "$rules" && find "$pack" -path '*/security/*' \( -name '*.yaml' -o -name '*.yml' \) \
    ! -name '*.test.yaml' ! -name '*.test.yml' -print) | while IFS= read -r rule; do
    mkdir -p "$selected/${rule%/*}"
    cp "$rules/$rule" "$selected/$rule"
  done
done

# Left out: the workflow scan (zizmor's unpinned-uses) checks how actions are
# pinned, with the repository's own policy. This rule can't take one, so it
# flags the `$/` actions of the same commit and our own at @main.
rm -f "$selected/yaml/github-actions/security/third-party-action-not-pinned-to-commit-sha".{yml,yaml}

# ── scan ────────────────────────────────────────────────────────────────────
# With the selected rules and the repository's own, failing on any finding.
args=(scan --error)
if [[ -n $sarif ]]; then args+=("--sarif-output=$sarif"); fi
# has_rules DIR: DIR holds at least one rule file.
has_rules() { [[ -d $1 && -n $(find "$1" \( -name '*.yaml' -o -name '*.yml' \) -print -quit) ]]; }

if has_rules "$selected"; then
  args+=(--config "$selected")
fi
if has_rules "$own_rules"; then
  args+=(--config "$own_rules")
fi
if ! has_rules "$selected" && ! has_rules "$own_rules"; then
  echo "No rules apply: the repository holds none of the languages opengrep-rules covers."
  exit 0
fi

echo "Rule packs: ${packs[*]:-none}"
status=0
opengrep "${args[@]}" . || status=$?

# ── rule ids ────────────────────────────────────────────────────────────────
# opengrep names a rule by its file's path, so the SARIF's ids start with
# the folder the rules were read from (the runner's temp directory, or
# .github/configs/opengrep): cut to the rule's own, such as
# python.lang.security.audit.subprocess-shell-true.
if [[ -n $sarif && -s $sarif ]]; then
  short='sub("^.*?(opengrep-security|configs\\.opengrep)\\."; "")'
  jq "(.runs[].results[]?.ruleId |= (. // \"\" | $short)) | (.runs[].tool.driver.rules[]?.id |= $short)" \
    "$sarif" > "$sarif.tmp" && mv "$sarif.tmp" "$sarif"
fi
exit "$status"
