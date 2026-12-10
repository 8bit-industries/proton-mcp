#!/usr/bin/env bash
# Copy of the 8bit-industries shared script run-action.sh; change the source and copy it again.
# Runs one composite action of this repository on a machine, without GitHub:
# the steps of its action.yml, in order, each with the environment its
# `env:` gives it, so a machine checks with the scripts, the pins and the
# configuration the Pipelines use.
#
#   .github/scripts/run-action.sh <action> [--env NAME=VALUE]... [--paths-from-args] [<file>...]
#   .github/scripts/run-action.sh --check <action>
#
#   --env NAME=VALUE     hands every step NAME, as a variable a step script
#                        reads beside its inputs: STAGED=true for
#                        scan-secrets, FIX=true for lint-markdown. It also
#                        stands in for a step's own `env:` NAME, whose
#                        expression is then not worked out: TOKEN_GIVEN=none
#                        for scan-workflows, IMAGES_DIR=<folder> for
#                        build-images and scan-images
#   --paths-from-args    sets input `paths` to the files given, one per line
#   --check              runs nothing: says whether the action is one this
#                        script can run, and fails naming what it cannot
#
# Run it from the root of the repository to check; the pre-commit hooks in
# .pre-commit-hooks.yaml do. Every input starts at its `default:`. A step's
# `env:` may hold a literal, `${{ inputs.<name> }}`,
# `${{ steps.<id>.outputs.<name> }}` or `${{ steps.<id>.outcome }}`;
# `${{ job.* }}`, `${{ github.* }}` and `${{ runner.* }}` are empty here. A
# step runs its own `run:`, which calls a script beside action.yml or a
# shared one in .github/scripts, with a GITHUB_OUTPUT of its own that later
# steps read. A `uses: actions/setup-node` step is skipped: the machine's own
# Node stands in. A `uses: actions/download-artifact` or
# `actions/upload-artifact` step is skipped when --env gives the folder that
# stands in for the artifact, under the name of the variable in which a
# step's `env:` holds the step's `path`: IMAGES_DIR for scan-images, which
# reads the images from it, and for build-images, which writes them there.
# After a step fails, the steps after it are
# skipped but the Report step, which runs `if: always()` as on a runner, and
# the run ends with the failed step's exit code. Anything else is refused
# before the first step runs.
#
# A step's output is shown with GitHub's workflow commands turned into
# terminal lines, as the 8bit walkthroughs print theirs:
# `::error file=F,line=L::message` becomes `✗ F:L  message` in bold red, a
# warning `! F:L  message` in bold amber, a notice `ℹ message` with a bold mark; a
# group (an Install step's) is framed as a tool's output is, `::group::Title`
# as a blank line and `── Title ───…`, `::endgroup::` as the line below it;
# `::add-mask::` goes; an annotation's title, a scan's rule, comes before its
# message. In colour when the output is a terminal and NO_COLOR is unset.
# The Report step's link to a job summary, which a machine has none of, goes
# too: its findings stay, as they show only once.
#
# Tools go to ~/.8bit/actions/<action> (INSTALL_DIR), which
# needs no root and is on the PATH of every step; an Install step that finds
# its pinned release there installs nothing. Needs bash 4, jq and yq (either
# the Go or the Python one).
set -euo pipefail

# ── colours and messages ────────────────────────────────────────────────────
# error() and the colours of the 8bit walkthroughs, copied verbatim from
# src/skills/walkthrough/base.sh of the organisation's skills, but for the
# colours this script does not use: change them there and copy them again.
# Empty when the output is not a terminal, so logs stay plain.
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && (( $(tput colors 2>/dev/null || echo 0) >= 8 )); then
  BOLD=$(tput bold) RESET=$(tput sgr0)
  # A warning in bold amber (bold yellow without 256 colours), an error in
  # bold red.
  if (( "$(tput colors)" >= 256 )); then AMBER="$BOLD$(tput setaf 214)"; else AMBER="$BOLD$(tput setaf 3)"; fi
  ERROR=$BOLD$(tput setaf 1)
else
  BOLD="" RESET="" AMBER="" ERROR=""
fi

# None with NO_COLOR either.
if [ -n "${NO_COLOR-}" ]; then BOLD="" RESET="" AMBER="" ERROR=""; fi

# error goes to stderr, so it is in colour only when stderr is a terminal too.
error() { local c=""; if [[ -t 2 ]]; then c=$ERROR; fi; printf '  %s✗ %s%s\n' "$c" "$1" "${c:+$RESET}" >&2; }

die() { error "run-action: $1"; exit 2; }
usage="usage: $0 <action> [--env NAME=VALUE]... [--paths-from-args] [<file>...] | --check <action>"

# ── parameters ──────────────────────────────────────────────────────────────
# Everything this script reads from the environment.
# Where the tools of every action are kept between runs.
tools=${TOOLS_DIR:-$HOME/.8bit/actions}
# ── arguments ───────────────────────────────────────────────────────────────
check=false
if [ "${1-}" = --check ]; then check=true; shift; fi
action=${1:?$usage}
shift
case "$action" in -* | */* | .*) die "$usage" ;; esac
paths_from_args=false
extra=()
files=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --env)
      [[ ${2-} =~ ^[A-Z_][A-Z0-9_]*= ]] || die "--env takes NAME=VALUE, not '${2-}'"
      extra+=("$2")
      shift 2
      ;;
    --paths-from-args) paths_from_args=true; shift ;;
    --) shift; files+=("$@"); break ;;
    -*) die "$usage" ;;
    *) files+=("$1"); shift ;;
  esac
done

# The names --env sets: a step's own `env:` of that name is not worked out.
# And those it sets to nothing, which is no folder to stand in for an artifact.
declare -A given=() empty=()
for setting in "${extra[@]}"; do
  given[${setting%%=*}]=1
  if [ -z "${setting#*=}" ]; then empty[${setting%%=*}]=1; fi
done

root=$(cd "$(dirname "$0")/../.." && pwd)
dir="$root/.github/actions/$action"
[ -f "$dir/action.yml" ] || die "no action '${action}' in ${root}/.github/actions"

# ── action.yml ──────────────────────────────────────────────────────────────
# As JSON, for jq. The Go yq (as on a runner) writes JSON when asked to; the
# Python one always does.
command -v jq > /dev/null || die "needs jq on the PATH"
command -v yq > /dev/null || die "needs yq on the PATH"
if yq --version 2>&1 | grep -q mikefarah; then
  json=$(yq -o=json '.' "$dir/action.yml")
else
  json=$(yq '.' "$dir/action.yml")
fi
[ "$(jq -r '.runs.using' <<< "$json")" = composite ] || die "${action} is not a composite action"

# expression <text>: what a value of action.yml stands for, printed; dies
# on an expression this script cannot work out. Reads `inputs` and
# `outputs`, set below.
expression() {
  local text=$1 inner
  if [[ $text != *'${{'* ]]; then printf '%s' "$text"; return; fi
  [[ $text =~ ^\$\{\{[[:space:]]*([^[:space:]]+)[[:space:]]*\}\}$ ]] \
    || die "${action}: cannot work out '${text}'"
  inner=${BASH_REMATCH[1]}
  if [[ $inner =~ ^inputs\.([A-Za-z0-9_-]+)$ ]]; then
    printf '%s' "${inputs[${BASH_REMATCH[1]}]-}"
  elif [[ $inner =~ ^steps\.([A-Za-z0-9_-]+)\.outputs\.([A-Za-z0-9_-]+)$ ]]; then
    printf '%s' "${outputs[${BASH_REMATCH[1]}.${BASH_REMATCH[2]}]-}"
  elif [[ $inner =~ ^steps\.([A-Za-z0-9_-]+)\.outcome$ ]]; then
    printf '%s' "${outcomes[${BASH_REMATCH[1]}]-}"
  elif [[ $inner =~ ^(job|github|runner)\.[A-Za-z0-9_.-]+$ ]]; then
    :
  else
    die "${action}: cannot work out '${text}'"
  fi
}

# ── check ───────────────────────────────────────────────────────────────────
# Every step before the first runs: a step this script cannot run stops it
# here, not halfway.
declare -A inputs=() outputs=() outcomes=()
# A step's run: one script beside action.yml, or a shared one.
script_run='^"\$GITHUB_ACTION_PATH/((\.\./\.\./scripts/)?[A-Za-z0-9_.-]+\.sh)"$'
count=$(jq '.runs.steps | length' <<< "$json")
# An artifact is a folder on the machine, one --env gives: what a download
# would fetch is there already, what an upload would send stays there. Under
# the name of every variable in which a step's `env:` holds the artifact
# step's `path`, however either spaces its expression. None given, one given
# empty, or no step that holds the path so, and the step is refused as any
# other action. Checked first, so an upload after the step that fills its
# folder names that folder's variable too, not the expression it holds.
for ((i = 0; i < count; i++)); do
  step=$(jq -c ".runs.steps[$i]" <<< "$json")
  name=$(jq -r --arg n "$((i + 1))" '.name // .id // "step \($n)"' <<< "$step")
  uses=$(jq -r '.uses // ""' <<< "$step")
  case "$uses" in actions/download-artifact@* | actions/upload-artifact@*) ;; *) continue ;; esac
  folders=$(jq -r --argjson step "$step" '
    def spaceless: tostring | gsub("\\s"; "");
    ($step.with.path // "" | spaceless) as $path
    | [.runs.steps[] | (.env // {}) | to_entries[] | select($path != "" and (.value | spaceless) == $path) | .key]
    | unique | join(" ")' <<< "$json")
  [ -n "$folders" ] || die "${action}: '${name}' uses ${uses}, which needs GitHub"
  for folder in $folders; do
    { [ -n "${given[$folder]-}" ] && [ -z "${empty[$folder]-}" ]; } \
      || die "${action}: '${name}' uses ${uses}, which needs GitHub: give the folder that holds its files with --env ${folder}=<folder>"
  done
done
for ((i = 0; i < count; i++)); do
  step=$(jq -c ".runs.steps[$i]" <<< "$json")
  name=$(jq -r --arg n "$((i + 1))" '.name // .id // "step \($n)"' <<< "$step")
  uses=$(jq -r '.uses // ""' <<< "$step")
  run=$(jq -r '.run // ""' <<< "$step")
  condition=$(jq -r '.if // ""' <<< "$step")
  if [ -n "$uses" ]; then
    case "$uses" in
      # The machine's own Node stands in for the one, and the artifacts
      # were checked above.
      actions/setup-node@* | actions/download-artifact@* | actions/upload-artifact@*) ;;
      *) die "${action}: '${name}' uses ${uses}, which needs GitHub" ;;
    esac
    continue
  fi
  if [ "$name" = Report ]; then
    [ "$condition" = "always()" ] || die "${action}: its Report step must run if: always()"
  else
    [ -z "$condition" ] || die "${action}: '${name}' runs if: ${condition}, which needs GitHub"
  fi
  jq -e 'has("working-directory") | not' <<< "$step" > /dev/null \
    || die "${action}: '${name}' sets a working-directory"
  [[ $run =~ $script_run ]] \
    || die "${action}: '${name}' runs '${run}', not one script beside action.yml or in .github/scripts"
  while IFS= read -r -d '' key && IFS= read -r -d '' value; do
    if [ -z "${given[$key]-}" ]; then expression "$value" > /dev/null; fi
  done < <(jq -j '(.env // {}) | to_entries[] | .key, "\u0000", (.value | tostring), "\u0000"' <<< "$step")
done
while IFS= read -r -d '' value; do
  expression "$value" > /dev/null
done < <(jq -j '(.inputs // {}) | to_entries[] | (.value.default // "" | tostring), "\u0000"' <<< "$json")
if [ "$check" = true ]; then exit 0; fi

# The terminal's width, for the frame lines of box.sh and of show(): read
# here, as a step's output is piped and the step can't see the terminal.
# Only in the terminal's foreground: a background process that touches it is
# stopped, as a bats test would be. timeout (gtimeout on macOS) ends the read
# if it blocks anyway; --foreground keeps stty in this foreground group,
# which timeout would otherwise move it out of, and so stop it. Without
# either, the read runs as it is: it is in the foreground.
if [ -z "${BOX_COLS:-}" ] && ps -o pgid=,tpgid= -p $$ 2>/dev/null | awk '$1 != $2 { exit 1 }'; then
  limit=()
  if command -v timeout > /dev/null; then limit=(timeout --foreground -k 1 1)
  elif command -v gtimeout > /dev/null; then limit=(gtimeout --foreground -k 1 1); fi
  BOX_COLS=$( { ${limit[@]+"${limit[@]}"} stty size < /dev/tty | cut -d' ' -f2; } 2>/dev/null || true)
  if [ -n "$BOX_COLS" ]; then export BOX_COLS; fi
fi
# The width of show()'s group lines: box.sh's frame lines, 72 at most.
show_width=72
case "${BOX_COLS:-}" in
  '' | *[!0-9]* | ?????*) ;;
  *)
    if [ "$((10#$BOX_COLS - 2))" -lt "$show_width" ]; then show_width=$((10#$BOX_COLS - 2)); fi
    if [ "$show_width" -lt 20 ]; then show_width=20; fi
    ;;
esac


# ── inputs ──────────────────────────────────────────────────────────────────
# Each at its default, and `paths` the files given when asked.
while IFS= read -r -d '' input && IFS= read -r -d '' value; do
  inputs[$input]=$(expression "$value")
done < <(jq -j '(.inputs // {}) | to_entries[] | .key, "\u0000", (.value.default // "" | tostring), "\u0000"' <<< "$json")
if [ "$paths_from_args" = true ]; then
  inputs[paths]=$(printf '%s\n' "${files[@]}")
fi

# ── runner ──────────────────────────────────────────────────────────────────
# What a runner gives every step: a scratch directory, removed afterwards,
# the action's own directory, and a job summary nobody reads here. The run
# the Report step would link to does not exist: its variables only hold
# something, as a step requires. The tools of the action are kept, and on
# the PATH.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GITHUB_ACTION_PATH="$dir" RUNNER_TEMP="$work" GITHUB_STEP_SUMMARY="$work/summary"
export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=local/run GITHUB_RUN_ID=0 GITHUB_RUN_ATTEMPT=1
export INSTALL_DIR="$tools/$action"
export PATH="$INSTALL_DIR:$PATH"
mkdir -p "$INSTALL_DIR"
# And of git's environment, only the index the commit is made from. A git
# hook hands the commands it starts the repository being committed
# (GIT_DIR, GIT_INDEX_FILE and the rest), which overrides `git -C`: a step
# that ran git on a directory of its own would act on that repository, a
# linked worktree's main checkout turned bare. Cleared, git finds the
# repository from the working directory, the root of the one to check. The
# settings of `git -c` stay: they belong to no repository. GIT_INDEX_FILE
# stays too, made absolute, as on `git commit -a` or `git commit <path>` it
# is not the repository's own index: the steps list and scan what the
# commit holds. A step that runs git on a directory of its own clears it
# there, as scan-code's rules.sh does.
index=${GIT_INDEX_FILE-}
if [ -n "$index" ] && [[ $index != /* ]]; then index=$PWD/$index; fi
mapfile -t git_local < <(git rev-parse --local-env-vars | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)')
unset "${git_local[@]}" git_local
if [ -n "$index" ]; then export GIT_INDEX_FILE=$index; fi

# ── workflow commands ───────────────────────────────────────────────────────
# show <report>: a step's output, its workflow commands turned into terminal
# lines; with `true`, the Report step's summary link is dropped too.
# The colours of the walkthroughs' error, warn and notice lines.
colours="$ERROR"$'\t'"$AMBER"$'\t'"$BOLD"$'\t'"$RESET"
show() {
  awk -v report="$1" -v colours="$colours" -v width="$show_width" '
    BEGIN { split(colours, c, "\t"); red = c[1]; amber = c[2]; bold = c[3]; off = c[4] }
    # Workflow-command escapes: % CR LF in a message, and : , in a property.
    function data(s) { gsub(/%0D/, "", s); gsub(/%0A/, " ", s); gsub(/%25/, "%", s); return s }
    function prop(s) { gsub(/%3A/, ":", s); gsub(/%2C/, ",", s); return data(s) }
    /^::(error|warning|notice)( [^:]*)?::/ {
      match($0, /^::[a-z]+/); level = substr($0, 3, RLENGTH - 2)
      rest = substr($0, RLENGTH + 1)
      split("", p)
      if (substr(rest, 1, 1) == " ") {
        end = index(rest, "::"); props = substr(rest, 2, end - 2); rest = substr(rest, end)
        n = split(props, kv, ",")
        for (k = 1; k <= n; k++) { eq = index(kv[k], "="); p[substr(kv[k], 1, eq - 1)] = prop(substr(kv[k], eq + 1)) }
      }
      message = data(substr(rest, 3))
      where = ("file" in p) ? p["file"] (("line" in p) ? ":" p["line"] : "") "  " : ""
      title = ("title" in p) ? p["title"] "  " : ""
      # As error, warn and notice of the walkthroughs print a line: a notice
      # with its mark in bold and the text plain.
      if (level == "error" || level == "warning") {
        mark = level == "error" ? "✗ " : "! "
        colour = level == "error" ? red : amber
        printf "  %s%s%s%s%s%s\n", colour, mark, title, where, message, off
      } else {
        printf "  %sℹ%s %s%s%s\n", bold, off, title, where, message
      }
      next
    }
    # rule(text): `── text ` and as many ─ as make it as wide as the lines of
    # box.sh tool_start and tool_end; with no text, the plain line. Counted in
    # characters, as some awks count length() in bytes: ─ is three, and a
    # group title is plain ASCII.
    function rule(text,   line, n, used) {
      line = text == "" ? "" : "── " text " "
      used = text == "" ? 0 : length(text) + 4
      for (n = used; n < width; n++) line = line "─"
      return line
    }
    /^::group::/ { printf "\n%s\n", rule(substr($0, 10)); next }
    /^::endgroup::/ { print rule(""); next }
    /^::add-mask::/ { next }
    report == "true" && /^  Summary: / { next }
    { print }
  '
}

# ── steps ───────────────────────────────────────────────────────────────────
# In order, each with its own env, its own GITHUB_OUTPUT read back for the
# steps after it, and the --env variables. After the first that fails only
# Report runs, and the run ends with that step's exit code.
failed=0
for ((i = 0; i < count; i++)); do
  step=$(jq -c ".runs.steps[$i]" <<< "$json")
  name=$(jq -r --arg n "$((i + 1))" '.name // .id // "step \($n)"' <<< "$step")
  id=$(jq -r '.id // ""' <<< "$step")
  if jq -e 'has("uses")' <<< "$step" > /dev/null; then continue; fi
  report=false
  if [ "$name" = Report ]; then report=true; fi
  if [ "$failed" -ne 0 ] && [ "$report" != true ]; then
    if [ -n "$id" ]; then outcomes[$id]=skipped; fi
    continue
  fi
  run=$(jq -r '.run' <<< "$step")
  [[ $run =~ $script_run ]]
  script=${BASH_REMATCH[1]}

  environment=()
  while IFS= read -r -d '' key && IFS= read -r -d '' value; do
    if [ -z "${given[$key]-}" ]; then environment+=("$key=$(expression "$value")"); fi
  done < <(jq -j '(.env // {}) | to_entries[] | .key, "\u0000", (.value | tostring), "\u0000"' <<< "$step")
  output="$work/output.$i"
  : > "$output"

  set +e
  env "${environment[@]}" "${extra[@]}" GITHUB_OUTPUT="$output" "$dir/$script" 2>&1 | show "$report"
  status=${PIPESTATUS[0]}
  set -e

  # name=value lines, and name<<DELIMITER blocks for a value of several:
  # read on a failure too, as the Report step needs where the reports went.
  if [ -n "$id" ]; then
    while IFS= read -r line; do
      if [[ $line =~ ^([A-Za-z0-9_-]+)\<\<(.+)$ ]]; then
        key=${BASH_REMATCH[1]} delimiter=${BASH_REMATCH[2]} value=""
        while IFS= read -r line && [ "$line" != "$delimiter" ]; do value+="${value:+$'\n'}$line"; done
        outputs[$id.$key]=$value
      elif [[ $line =~ ^([A-Za-z0-9_-]+)=(.*)$ ]]; then
        outputs[$id.${BASH_REMATCH[1]}]=${BASH_REMATCH[2]}
      fi
    done < "$output"
  fi

  if [ "$status" -ne 0 ]; then
    if [ "$failed" -eq 0 ]; then failed=$status; fi
    if [ -n "$id" ]; then outcomes[$id]=failure; fi
  elif [ -n "$id" ]; then
    outcomes[$id]=success
  fi
done
exit "$failed"
