#!/usr/bin/env bash
#
# An 8bit walkthrough: takes a person through a procedure, one screen per
# stage.
#
# Everything above the "STEPS" marker is the walkthrough library of 8bit
# industries, a verbatim copy of src/skills/walkthrough/base.sh of the
# organisation's skills. Never edit it in a walkthrough: change it at its
# source, then copy it again into every walkthrough. The script's own
# settings and stages go below the marker.
#
# Parts of it come from Matt Pocock's wizard template, under this MIT licence:
# https://github.com/mattpocock/skills/tree/main/skills/engineering/wizard
#
# Copyright (c) 2026 Matt Pocock
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

set -euo pipefail

# bash 4.4 or newer: before it, set -u treats an empty array as unset, and
# macOS's /bin/bash is 3.2. On a Mac, install a newer bash with Homebrew.
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
  printf '✗ this needs bash 4.4 or newer, not %s: on macOS, brew install bash\n' "$BASH_VERSION" >&2
  exit 1
fi

# A UTF-8 locale, so ${#…} counts characters, not bytes. C.UTF-8 where the
# locale has none.
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
  *UTF-8* | *utf8* | *UTF8* | *utf-8*) ;;
  *) export LC_ALL=C.UTF-8 ;;
esac

# ── settings (each script sets these below the marker) ────────────────────
# Plain defaults, never read from the environment: an exported YES or
# ENV_FILE must not answer questions or pick the file values go to.
NAME="WALKTHROUGH"           # the box's title, in capitals: CLAUDE-RC INSTALLER
EMOJI="🧭"                    # before the title, and in --help
STAGES=()                     # "emoji|Title" for each stage this run shows
SCRIPT="install.sh"            # its file name, for --help
USAGE_ARGS=""                 # its arguments, for --help's first line: d|s|p
USAGE=""                      # what --help prints after the common flags
ENV_FILE="/dev/null"              # where ask and write_env keep values

# ── colours and messages ──────────────────────────────────────────────────
# Empty when the output is not a terminal, so logs stay plain. LINKS: 1 when
# a path may be a link to click, see links.
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && (( $(tput colors 2>/dev/null || echo 0) >= 8 )); then
  LINKS=1
  BOLD=$(tput bold) DIM=$(tput dim) RESET=$(tput sgr0)
  GREEN=$(tput setaf 2)
  # A warning in bold amber (bold yellow without 256 colours), an error in
  # bold red.
  if (( "$(tput colors)" >= 256 )); then
    AMBER="$BOLD$(tput setaf 214)"
  else
    AMBER="$BOLD$(tput setaf 3)"
  fi
  ERROR=$BOLD$(tput setaf 1)
  # The plain colours of a diff, see diff_lines: red, amber, and a dark and
  # a light grey (dim and plain without 256 colours).
  RED=$(tput setaf 1)
  if (( "$(tput colors)" >= 256 )); then
    CHANGED=$(tput setaf 214) DARK=$(tput setaf 242) LIGHT=$(tput setaf 250)
  else
    CHANGED=$(tput setaf 3) DARK=$DIM LIGHT=""
  fi
else
  LINKS=0
  BOLD="" DIM="" RESET="" GREEN="" AMBER="" ERROR=""
  RED="" CHANGED="" DARK="" LIGHT=""
fi

# The messages: a path in one is a link to click, see links.
step()  { _LIST_ENDED=0; printf '  %s•%s %s\n' "$DIM" "$RESET" "$(links "$1")"; }
note()  { _LIST_ENDED=0; printf '  %s%s%s\n' "$DIM" "$(links "$1")" "$RESET"; }
# notice: something to know that needs nothing now, in plain text.
notice() { _LIST_ENDED=0; printf '  %sℹ%s %s\n' "$BOLD" "$RESET" "$(links "$1")"; }
done_() { _LIST_ENDED=0; printf '  %s✓%s %s%s%s %s\n' "$BOLD$GREEN" "$RESET" "$GREEN" "$1" "$RESET" "$(links "${2:-}")"; }
warn()  { _LIST_ENDED=0; printf '  %s! %s%s\n' "$AMBER" "$(links "$1")" "$RESET"; }
# refused: a change the script won't make, such as a billed row it keeps;
# looks like warn, and like a ! line of diff_lines.
refused() { warn "$1"; }
# error goes to stderr, so it is in colour, and its paths links, only when
# stderr is a terminal too.
error() {
  local c="" text LINKS=0
  _LIST_ENDED=0
  if [[ -t 2 && -n $ERROR ]]; then c=$ERROR LINKS=1; fi
  text=$(links "$1")
  printf '  %s✗ %s%s\n' "$c" "$text" "${c:+$RESET}" >&2
}
tilde() { printf '%s' "${1/#$HOME/\~}"; }

# links TEXT: the text, each word with a / that names a file or folder that
# exists a link a terminal opens with a click: ~ is the home folder, and a
# relative path is looked up in the current folder, then in LINK_ROOT, which
# a script may set to its repository. It shows as it is, its spaces and a
# closing : , . ; or ) kept: the link is a file:// URL behind it (OSC 8).
# Plain when the output is not a terminal (LINKS=0).
LINK_ROOT=""
links() {
  local rest=$1 out="" word tail path root url c i LC_ALL=C
  if (( ! LINKS )) || [[ $rest != */* ]]; then printf '%s' "$rest"; return; fi
  while [[ -n $rest ]]; do
    if [[ $rest == " "* ]]; then out+=" " rest=${rest:1}; continue; fi
    word=${rest%% *} rest=${rest:${#word}}
    tail=""
    while [[ $word == *[:,.\;\)] ]]; do tail=${word: -1}$tail word=${word%?}; done
    path=""
    if [[ $word == */* ]]; then
      for root in "" "$PWD" "$LINK_ROOT"; do
        case $word in
          \~/*) [[ -z $root ]] && path=$HOME/${word:2} ;;
          /*) [[ -z $root ]] && path=$word ;;
          *) [[ -n $root ]] && path=$root/$word ;;
        esac
        if [[ -n $path && -e $path ]]; then break; fi
        path=""
      done
    fi
    if [[ -n $path ]]; then
      # The path, every byte but a safe one as %XX.
      url=""
      for (( i = 0; i < ${#path}; i++ )); do
        c=${path:i:1}
        case $c in
          [A-Za-z0-9/._~-]) url+=$c ;;
          *) printf -v c '%%%02X' "'$c"; url+=$c ;;
        esac
      done
      word=$'\e]8;;file://'"${HOSTNAME:-}$url"$'\e\\'"$word"$'\e]8;;\e\\'
    fi
    out+=$word$tail
  done
  printf '%s' "$out"
}

# heading TEXT: a section of a screen, such as 🧭 Contents, in bold.
heading() { _LIST_ENDED=0; printf '\n  %s%s%s\n' "$BOLD" "$1" "$RESET"; }

# diff_lines: lines from stdin, indented and coloured like a git diff by
# their first character after any spaces: + added in green, - removed in
# red, ~ changed in amber, = unchanged in dark grey, > skipped in light grey,
# ! refused in bold amber, as refused. Any other line is plain. The - and +
# of a change come under its ~ line, indented by two spaces.
diff_lines() {
  local line colour
  while IFS= read -r line; do
    case ${line#"${line%%[! ]*}"} in
      "+ "*) colour=$GREEN ;;
      "- "*) colour=$RED ;;
      "~ "*) colour=$CHANGED ;;
      "= "*) colour=$DARK ;;
      "> "*) colour=$LIGHT ;;
      "! "*) colour=$AMBER ;;
      *) colour="" ;;
    esac
    printf '  %s%s%s\n' "$colour" "$line" "${colour:+$RESET}"
  done
}

# ── the 8bit box ──────────────────────────────────────────────────────────
# box <line> <line> <line> [<line>]: three or four lines in a box, with the
# logo on the left, after a blank line that sets it apart from what came
# before. On a terminal the right border is moved to its column, so it stays
# straight beside an emoji; in a log it may be a column off.
box() {
  local logo=(" █▀█ " "██▀██" "▀▀▀▀▀") width=0 line rule i
  if (( $# > 3 )); then logo=(" ▄▄▄ " "▄█▄█▄" "██▄██" "     "); fi
  for line in "$@"; do
    if (( ${#line} > width )); then width=${#line}; fi
  done
  printf -v rule '%*s' $((width + 11)) ''
  rule=${rule// /─}
  printf '\n╭%s╮\n' "$rule"
  for ((i = 0; i < ${#logo[@]}; i++)); do
    line=${*:i+1:1}
    printf '│  %s  %s%*s  ' "${logo[i]}" "$line" $((width - ${#line})) ''
    if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then printf '\e[%dG│\e[K\n' $((width + 13)); else printf '│\n'; fi
  done
  printf '╰%s╯\n' "$rule"
}

# tool_start <tool>: a line opening the tool's own output, after a blank
# line, as `── <tool> ───…`; tool_end: the line closing it. Both are 40
# columns: a line already printed can't follow a terminal made narrower.
rule_width=40
tool_start() {
  local text="── $1 " rule pad
  _LIST_ENDED=0
  # A title wider than the line gets no rule after it, rather than a wider one.
  pad=$((rule_width - ${#text}))
  if (( pad < 0 )); then pad=0; fi
  printf -v rule '%*s' "$pad" ''
  printf '\n%s%s\n' "$text" "${rule// /─}"
}
tool_end() {
  local rule
  _LIST_ENDED=0
  printf -v rule '%*s' "$rule_width" ''
  printf '%s\n' "${rule// /─}"
}

# ── questions ─────────────────────────────────────────────────────────────
# Every question a walkthrough asks, in one look: a ? in bold 8bit purple. A
# script that is not a walkthrough may copy this section alone, from here to
# the end marker; it needs BOLD, DIM, RESET, GREEN, note and error.
#
# With --yes (YES=1) nothing waits: each question shows what it took.
#   confirm  no          want         yes
#   ask      the current value, or fails without one
#   ask_secret  the exported variable, or fails without one
#   choose_one  the first item       choose_many  the items ticked at start
YES=0 # set by --yes only, never from the environment
# A question in bold 8bit purple: the brand's Primary #AE97F7 where the
# terminal shows true colour, else the nearest of 256 (141), else magenta.
QUESTION=""
if [[ -n $RESET ]]; then
  case "${COLORTERM:-}" in
    truecolor | 24bit) QUESTION=$BOLD$'\e[38;2;174;151;247m' ;;
    *) if (( $(tput colors 2>/dev/null || echo 0) >= 256 )); then QUESTION=$BOLD$(tput setaf 141); else QUESTION=$BOLD$(tput setaf 5); fi ;;
  esac
fi

# _existing KEY: KEY's value in ENV_FILE, if any, with write_env's single
# quotes or a plain dotenv double-quoted value undone.
_existing() {
  [[ -f "${ENV_FILE:-}" ]] || return 1
  local line value sq="'\\''"; line=$(LC_ALL=C grep -aE "^${1}=" "$ENV_FILE" | tail -n1) || return 1
  value="${line#*=}"
  if [[ "$value" == \'*\' ]]; then value="${value:1:${#value}-2}"; value="${value//"$sq"/\'}"
  elif [[ "$value" == \"*\" ]]; then
    value="${value:1:${#value}-2}"
    [[ "$value" == *[\\\$\"]* ]] && return 1   # escapes, $ or ": can't decode safely; ask again
  fi
  printf '%s' "$value"
}

# _took "question" "answer": a question --yes answered, and how.
_took() { _LIST_ENDED=0; printf '  %s? %s%s %s%s (--yes)%s\n' "$QUESTION" "$1" "$RESET" "$DIM" "$2" "$RESET"; }

# confirm "question": yes or no, Enter means no. Succeeds on yes.
confirm() {
  local reply=""
  _LIST_ENDED=0
  if (( YES )); then _took "$1 [y/N]" no; return 1; fi
  printf '  %s? %s [y/N]%s ' "$QUESTION" "$1" "$RESET"
  read -r reply || true
  [[ "$reply" =~ ^[Yy] ]]
}

# want "question": yes or no, Enter means yes. Succeeds on yes.
want() {
  local reply=""
  _LIST_ENDED=0
  if (( YES )); then _took "$1 [Y/n]" yes; return 0; fi
  printf '  %s? %s [Y/n]%s ' "$QUESTION" "$1" "$RESET"
  read -r reply || true
  [[ ! "$reply" =~ ^[Nn] ]]
}

# ask KEY "question": a line of text into $KEY, edited with Readline. The
# value already in ENV_FILE is the default: Enter keeps it.
ask() {
  local key="$1" prompt="$2" current input s=$'\001' e=$'\002' p rc=0
  _LIST_ENDED=0
  current=$(_existing "$key" || true)
  if (( YES )); then
    if [[ -z "$current" ]]; then error "${prompt%:}: none saved yet; run it without --yes"; return 1; fi
    _took "$prompt" "$current"; printf -v "$key" '%s' "$current"; return 0
  fi
  # Readline needs the colour codes wrapped in \001..\002 to place the cursor.
  p="  $s$QUESTION$e? $prompt$s$RESET$e "
  [[ -n "$current" ]] && p+="$s$DIM${e}[Enter keeps current]$s$RESET$e "
  read -e -r -p "$p" input || rc=1
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# ask_secret KEY "question": as ask, but nothing shows as it is typed, and
# never from a file: the default is the exported variable KEY, the only place
# --yes takes it from.
ask_secret() {
  local key="$1" prompt="$2" current input rc=0
  _LIST_ENDED=0
  current=$(printenv "$key" || true)
  if (( YES )); then
    if [[ -z "$current" ]]; then error "${prompt%:}: export $key, or run it without --yes"; return 1; fi
    _took "$prompt" "from \$$key"; printf -v "$key" '%s' "$current"; return 0
  fi
  printf '  %s? %s%s ' "$QUESTION" "$prompt" "$RESET"
  [[ -n "$current" ]] && printf '%s[Enter keeps $%s]%s ' "$DIM" "$key" "$RESET"
  read -rs input || rc=1
  printf '\n'
  if (( rc )) && [[ -z "$input" ]]; then return 1; fi
  [[ -z "$input" && -n "$current" ]] && input="$current"
  printf -v "$key" '%s' "$input"
}

# The lists: drawn in place, read from the keyboard. ↑↓ (or k j) move, space
# ticks, a ticks all or none, Enter goes on, q cancels.
PICKED=()     # choose_many: the ticked labels, in list order
LEFT_OUT=()   # choose_many: the others
PICKED_ONE="" # choose_one: the label picked
_LIST_ENDED=0 # a list just ended, with its blank line, and nothing printed
              # since: done_stage adds none. Every message and question sets
              # it back to 0; output from a pipe, such as diff_lines, can't,
              # so end it with tool_end or a message.

# A list hides the cursor, turns off line wrap and turns off the terminal's
# echo: all come back however the script ends.
# A script that sets an EXIT trap of its own calls _restore from it.
_STTY="" # the terminal's settings while a list is up, to put back
_restore() {
  if [[ -t 1 ]]; then printf '\e[?25h\e[?7h'; fi
  if [[ -n "$_STTY" ]]; then stty "$_STTY" 2>/dev/null || true; _STTY=""; fi
}
trap _restore EXIT
trap 'exit 130' INT

# _list many|one "question" "label|description[|off]" ...: draws the list and
# reads keys until Enter. With many, an item ending in |off starts unticked.
# Fails when q cancels it.
_list() {
  local mode="$1" question="$2" item i n cur=0 key rest width=0 hint all mark tick cols room desc rest_
  shift 2
  local labels=() descs=() ticks=()
  for item in "$@"; do
    labels+=("${item%%|*}")
    rest_=${item#*|}; [[ "$item" == *"|"* ]] || rest_=""
    if [[ "$rest_" == *"|off" ]]; then descs+=("${rest_%|off}"); ticks+=(0); else descs+=("$rest_"); ticks+=(1); fi
    if (( ${#labels[-1]} > width )); then width=${#labels[-1]}; fi
  done
  n=${#labels[@]}
  if (( n == 0 )); then note "nothing to pick from"; return 1; fi
  hint="↑↓ move · enter pick · q cancel"
  [[ $mode == many ]] && hint="↑↓ move · space tick · a all · enter ok · q cancel"
  # The keys on the line below the question, under its first letter.
  printf '  %s? %s%s\n    %s%s%s\n\n' "$QUESTION" "$question" "$RESET" "$DIM" "$hint" "$RESET"
  # A line wider than the terminal would wrap and take two rows, and the
  # redraw, n rows up, would then start too low: cut each description to
  # fit, and turn off wrapping while the list is up.
  cols=$(tput cols 2>/dev/null || echo 80)
  room=$(( cols - width - 11 ))
  [[ -t 1 ]] && printf '\e[?25l\e[?7l'
  # read -s turns echo off only while it waits: a key pressed during a
  # redraw would show as ^[[A. Off for as long as the list is up.
  if [[ -t 0 ]] && (( ! YES )); then _STTY=$(stty -g) && stty -echo -icanon; fi
  # --yes draws the list once, as it starts, and takes it: Enter.
  if (( YES )); then key=""; else key=x; fi
  local drawn=0
  while :; do
    # Off a terminal the list is drawn once, and the pick shown at the end:
    # a redraw moves the cursor up, which a log can't.
    if (( drawn )) && [[ ! -t 1 ]]; then :; else
    for ((i = 0; i < n; i++)); do
      desc=${descs[i]}
      if (( ${#desc} > room )); then
        if (( room > 1 )); then desc="${desc:0:room-1}…"; else desc=""; fi
      fi
      mark="  " tick=""
      if (( i == cur )); then mark="$QUESTION❯$RESET "; fi
      if [[ $mode == many ]]; then
        if (( ticks[i] )); then tick="${GREEN}[x]${RESET} "; else tick="[ ] "; fi
      fi
      [[ -t 1 ]] && printf '\e[2K'
      printf '  %s%s%-*s  %s%s%s\n' "$mark" "$tick" "$width" "${labels[i]}" "$DIM" "$desc" "$RESET"
    done
    fi
    drawn=1
    if [[ -z "$key" ]]; then break; fi
    IFS= read -rsn1 key || key=""
    if [[ $key == $'\e' ]]; then
      IFS= read -rsn2 -t 0.1 rest || rest=""
      key+=$rest
    fi
    case "$key" in
      $'\e[A' | k) cur=$(((cur - 1 + n) % n)) ;;
      $'\e[B' | j) cur=$(((cur + 1) % n)) ;;
      ' ') if [[ $mode == many ]]; then ticks[cur]=$((1 - ticks[cur])); fi ;;
      a | A)
        if [[ $mode == many ]]; then
          all=1
          for ((i = 0; i < n; i++)); do (( ticks[i] )) || all=0; done
          for ((i = 0; i < n; i++)); do ticks[i]=$((1 - all)); done
        fi
        ;;
      q | Q)
        _restore
        printf '\n'
        note "cancelled"
        return 1
        ;;
      '') break ;;
    esac
    if [[ -t 1 ]]; then printf '\e[%dA' "$n"; fi
  done
  _restore
  if [[ ! -t 1 ]] && (( ! YES )); then printf '  %s❯%s %s\n' "$QUESTION" "$RESET" "${labels[cur]}"; fi
  # A blank line ends the list, as one follows its question.
  printf '\n'
  # shellcheck disable=SC2034  # read by done_stage, in the flow section
  _LIST_ENDED=1
  # shellcheck disable=SC2034  # read by the script, below the marker
  PICKED=() LEFT_OUT=() PICKED_ONE="${labels[cur]}"
  for ((i = 0; i < n; i++)); do
    if (( ticks[i] )); then PICKED+=("${labels[i]}"); else LEFT_OUT+=("${labels[i]}"); fi
  done
  return 0
}

# choose_one "question" "label|description" ...: a radio list, the first item
# picked to start with. Sets PICKED_ONE.
choose_one() { _list one "$@"; }

# choose_many "question" "label|description[|off]" ...: a checkbox list,
# every item ticked to start with but those ending in |off. Sets PICKED and
# LEFT_OUT.
choose_many() { _list many "$@"; }

# picked LABEL: whether the last choose_many ticked LABEL.
picked() {
  local p
  for p in "${PICKED[@]}"; do [[ "$p" == "$1" ]] && return 0; done
  return 1
}
# ── end of questions ──────────────────────────────────────────────────────

# ── values ────────────────────────────────────────────────────────────────
WRITTEN_ENV=()    # keys write_env wrote this run
WRITTEN_SECRET=() # secrets set_secret set this run
SKIPPED=()        # what is left to do by hand: finish lists it under 👉 Next

# write_env KEY VALUE: sets KEY='VALUE' in ENV_FILE, replacing any line of
# KEY, and sets $KEY. Creates ENV_FILE at mode 0600.
write_env() {
  local key="$1" value="$2" tmp sq="'\\''"
  [[ -e "$ENV_FILE" ]] || (umask 077 && : > "$ENV_FILE")
  tmp=$(mktemp)
  # As bytes: a line that is not UTF-8 would make grep drop it as binary.
  LC_ALL=C grep -avE "^${key}=" "$ENV_FILE" > "$tmp" || true
  printf "%s='%s'\n" "$key" "${value//\'/$sq}" >> "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  # 0600 also for a file that was there already, as copied from an example.
  if [[ -f "$ENV_FILE" ]]; then chmod 600 "$ENV_FILE"; fi
  printf -v "$key" '%s' "$value"
  WRITTEN_ENV+=("$key")
  done_ "wrote" "$key → $(tilde "$ENV_FILE")"
}

# set_secret NAME VALUE: a GitHub Actions secret, with gh. Left for later,
# and listed by finish, when gh is not ready.
set_secret() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if printf '%s' "$value" | gh secret set "$name" >/dev/null 2>&1; then
      WRITTEN_SECRET+=("$name")
      done_ "set" "GitHub secret $name"
      return
    fi
  fi
  SKIPPED+=("GitHub secret $name: gh secret set $name")
  warn "gh not ready: GitHub secret $name left for later"
}

# set_var NAME VALUE: a GitHub Actions variable, with gh.
set_var() {
  local name="$1" value="$2"
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    if gh variable set "$name" --body "$value" >/dev/null 2>&1; then
      done_ "set" "GitHub variable $name"
      return
    fi
  fi
  SKIPPED+=("GitHub variable $name: gh variable set $name")
  warn "gh not ready: GitHub variable $name left for later"
}

# open_url URL: opens it in the person's browser, WSL included.
open_url() {
  local url="$1"
  done_ "opening" "$url"
  # In the background: some openers wait for the browser to close.
  # explorer.exe exits 1 even when it opened the page.
  if   command -v wslview      >/dev/null 2>&1; then (wslview "$url" >/dev/null 2>&1 &)
  elif command -v explorer.exe >/dev/null 2>&1; then (explorer.exe "$url" >/dev/null 2>&1 &)
  elif command -v xdg-open     >/dev/null 2>&1; then (xdg-open "$url" >/dev/null 2>&1 &)
  elif command -v open         >/dev/null 2>&1; then (open "$url" >/dev/null 2>&1 &)
  else warn "no browser: open $url yourself"; fi
}

# ── flow ──────────────────────────────────────────────────────────────────

ARGS=()          # what parse_flags left: the script's own arguments
_STAGE_INDEX=0

# usage: the common flags, then the script's own USAGE.
usage() {
  printf 'Usage: %s [-y | --yes] [-h | --help]%s\n\n' "$SCRIPT" "${USAGE_ARGS:+ $USAGE_ARGS}"
  printf '  -y, --yes    Take every default without asking. Runs without a terminal.\n'
  printf '  -h, --help   Show this help.\n'
  [[ -n "$USAGE" ]] && printf '\n%s\n' "$USAGE"
  return 0
}

# own_flag FLAG: a script defines it to take a flag of its own; succeeds when
# it did. Unknown flags are an error.
own_flag() { return 1; }

# start "$@": reads the flags into YES and ARGS, then makes sure there is a
# terminal to ask on. Under `curl | bash` stdin is the script, so questions
# read /dev/tty; with --yes nothing is asked, so none is needed.
start() {
  while (( $# )); do
    case "$1" in
      -y | --yes) YES=1 ;;
      -h | --help) usage; exit 0 ;;
      --) shift; ARGS+=("$@"); break ;;
      -*) own_flag "$1" || { error "unknown flag $1"; usage >&2; exit 2; } ;;
      *) ARGS+=("$1") ;;
    esac
    shift
  done
  if [[ ! -t 0 ]] && (( ! YES )); then
    if { : < /dev/tty; } 2>/dev/null; then
      exec < /dev/tty
    else
      error "no terminal to ask on: run it with --yes"
      exit 1
    fi
  fi
}

# _clear: a fresh screen for each stage, so only it shows. Nothing in a log.
# With --yes nothing waits between screens, so none is cleared: what each
# stage printed, its warnings and errors, stays to read. Scrollback stays too.
_clear() {
  [[ -t 1 ]] && (( ! YES )) || return 0
  printf '\033[2J\033[H'
}

# pause "message": waits for Enter. --yes goes straight on.
pause() {
  if (( YES )); then return; fi
  printf '  %s%s%s ' "$DIM" "${1:-Press Enter to continue}" "$RESET"
  read -r _ || true
}

# emoji_of "Title": the stage's emoji, from STAGES.
emoji_of() {
  local s
  for s in "${STAGES[@]}"; do
    if [[ "${s#*|}" == "$1" ]]; then printf '%s' "${s%%|*}"; return; fi
  done
  printf '•'
}

# plan "line" ...: what a screen does, one short line each.
plan() {
  local line
  for line in "$@"; do step "$line"; done
  printf '\n'
}

# intro "line" ...: the opening screen. The box, 🧭 Contents with every
# stage of STAGES, then what the walkthrough does.
intro() {
  local i s
  _clear
  box "👾 8bit industries" "$EMOJI $NAME" "${#STAGES[@]} stages · one screen each" "Ctrl-C stops it; safe to run again"
  heading "🧭 Contents"
  printf '\n'
  for ((i = 0; i < ${#STAGES[@]}; i++)); do
    s=${STAGES[i]}
    printf '  %2d. %s %s\n' $((i + 1)) "${s%%|*}" "${s#*|}"
  done
  printf '\n'
  plan "$@"
  pause "Press Enter to start"
}

# stage "Title": a new screen. The box with the stage's number and title.
SECTION=""       # the stage now running: record files under it
stage() {
  _clear
  _LIST_ENDED=0
  _STAGE_INDEX=$((_STAGE_INDEX + 1))
  SECTION="$1"
  # The count beside the stage's title, where the screen is.
  box "👾 8bit industries" "$EMOJI $NAME" "$(emoji_of "$1") $1 · stage $_STAGE_INDEX/${#STAGES[@]}"
  printf '\n'
}

# done_stage: the end of a screen; waits for Enter. A blank line before the
# prompt, unless the screen ended with a list, which printed one.
done_stage() {
  if (( ! _LIST_ENDED )); then printf '\n'; fi
  _LIST_ENDED=0
  pause "Press Enter for the next stage"
}

# ── what went where: the closing summary ─────────────────────────────────
SUMMARY_SECTIONS=() # the stages that recorded something, in order
SUMMARY_ITEMS=()    # "stage<TAB>what<TAB>where"

# record WHAT WHERE: one line of 📋 Summary, under the current stage.
record() {
  local s key known=0
  key="$(emoji_of "$SECTION") $SECTION"
  for s in "${SUMMARY_SECTIONS[@]}"; do
    if [[ "$s" == "$key" ]]; then known=1; break; fi
  done
  (( known )) || SUMMARY_SECTIONS+=("$key")
  SUMMARY_ITEMS+=("$key"$'\t'"$1"$'\t'"${2/#$HOME/\~}")
}

# summary: what each stage recorded, grouped per stage in the order they ran,
# each path a link to click. A WHAT that starts with a mark is coloured as
# diff_lines colours it: + made in green, ~ changed in amber, - removed in
# red, = unchanged in dark grey.
summary() {
  local sec item s what where width colour
  for sec in "${SUMMARY_SECTIONS[@]}"; do
    # The longest WHAT. Padded by hand, here and below: printf's width
    # counts bytes, so an é would push its arrow out of line.
    width=0
    for item in "${SUMMARY_ITEMS[@]}"; do
      IFS=$'\t' read -r s what where <<<"$item"
      [[ "$s" == "$sec" ]] || continue
      if (( ${#what} > width )); then width=${#what}; fi
    done
    tool_start "$sec"
    for item in "${SUMMARY_ITEMS[@]}"; do
      IFS=$'\t' read -r s what where <<<"$item"
      [[ "$s" == "$sec" ]] || continue
      case $what in
        "+ "*) colour=$GREEN ;;
        "~ "*) colour=$CHANGED ;;
        "- "*) colour=$RED ;;
        "= "*) colour=$DARK ;;
        *) colour="" ;;
      esac
      printf '  %s%s%s%*s  %s→%s %s\n' "$colour" "$what" "${colour:+$RESET}" "$((width - ${#what}))" "" "$DIM" "$RESET" "$(links "$where")"
    done
    tool_end
  done
}

# finish "next step" ...: the closing screen. The result box, 📋 Summary,
# what is left to do by hand, then what to do next.
finish() {
  local result s
  # The screen's name, as a stage box names its stage, and the counts beside it.
  result="📋 Summary · ${#STAGES[@]} stages"
  _clear
  if (( ${#SKIPPED[@]} )); then result="$result · ${#SKIPPED[@]} left to do"; fi
  box "👾 8bit industries" "$EMOJI $NAME" "$result"
  summary
  # 👉 Next: what is left to do by hand, as warnings, then the next steps.
  if (( ${#SKIPPED[@]} + $# )); then
    heading "👉 Next"
    for s in ${SKIPPED[@]+"${SKIPPED[@]}"}; do warn "$s"; done
    if (( $# )); then plan "$@"; else printf '\n'; fi
  fi
  printf '  %s%s✓ Done%s\n\n' "$BOLD" "$GREEN" "$RESET"
}

# ──────────────────────────────────────────────────────────────────────────
# STEPS: the script's own part, below. Set NAME, EMOJI, STAGES and USAGE,
# then run it from one function, called on the last line: bash then reads
# the whole file before the first question, so an edit mid-run can't break it.
# ──────────────────────────────────────────────────────────────────────────

# proton-mcp's installer. Run it from a checkout (./install.sh), or straight
# from the latest release on GitHub, which asks where to put proton-mcp and
# downloads that release there, without git:
#
#   curl -fsSL https://github.com/8bit-industries/proton-mcp/releases/latest/download/install.sh | bash

NAME="PROTON-MCP INSTALLER"
EMOJI="⚛️"
SCRIPT="install.sh"
USAGE_ARGS="[--uninstall]"
STAGES=(
  "🔍|Prerequisites"
  "🐳|Images"
  "🔐|Proton Mail credentials"
  "🔑|Agent MCP credentials"
  "📮|Mail auth matrix"
  "🔑|Token auth matrix"
  "🚀|Start"
  "🧪|Test"
  "🤖|Agents setup"
)
USAGE="  Safe to run again: it keeps what is set up and asks before changing it.
  With --yes it keeps every saved file and sends no mail.

  --uninstall      Removes proton-mcp, asking for each part; with --yes,
                   every part, the volumes and the installation folder too.

  Piped from curl, the flags go after: bash -s -- --yes

  PROTON_MCP_DIR      Where proton-mcp goes, run from GitHub (skips the question).
  PROTON_MCP_VERSION  The release to install, such as v0.1.0 (default: the latest)."
ENV_FILE="src/.env"
UNINSTALL=0

# own_flag FLAG: this script's own flag, --uninstall.
own_flag() {
  case $1 in
    --uninstall) UNINSTALL=1 ;;
    *) return 1 ;;
  esac
}

# ── proton-mcp's own helpers ──────────────────────────────────────────────
# is_install DIR: whether DIR is a proton-mcp installation.
is_install() {
  [[ -f $1/src/compose.yaml && -d $1/src/mcp ]]
}

# here: the checkout this script runs from. Empty under `curl | bash`, where
# the script comes from stdin rather than a file.
here() {
  local f="${BASH_SOURCE[0]:-}" d
  [[ -n "$f" && -f "$f" ]] || return 0
  d=$(cd "$(dirname "$(readlink -f "$f")")" && pwd)
  is_install "$d" && printf '%s' "$d"
  return 0
}
ROOT=$(here) # empty until Download, run from GitHub
LINK_ROOT=$ROOT
RELEASES="https://github.com/8bit-industries/proton-mcp/releases"
ASSET="proton-mcp.tar.gz" # the source of a release, with ASSET.sha256 beside it
# What is the installation's own in a folder that neither lists its release's
# files nor is a git checkout (own_files). secrets/ and the two matrices were
# kept here before they moved to CONFIG_DIR, which move_config does after the
# download.
KEEP=(src/.env secrets config/mail-auth-matrix.csv config/token-auth-matrix.csv)
DEFAULT_DIR="$HOME/.8bit/proton-mcp"
PROJECT="proton-mcp" # compose's project name: the stack, from any folder
PORT=8080
URL="http://127.0.0.1:$PORT/mcp"
MCP_IMAGE="proton-mcp-server"
PROXY_IMAGE="proton-mcp-proxy"
MAIL_IMAGE="proton-mcp-mail"
VAULT="proton-mcp_mail-vault"
OLD_VAULT="proton-mcp_bridge-vault" # its name before; moved over once
# set_config [ENV]: where your setup lives, outside the checkout, so a new
# clone or --uninstall of the folder keeps it: the matrices, the secrets
# and the agent token, side by side. PROTON_MCP_CONFIG from the environment, else from
# the checkout's .env (ENV, default ENV_FILE), where compose reads it too.
set_config() {
  local saved=""
  if [[ -z ${PROTON_MCP_CONFIG:-} ]]; then
    saved=$(ENV_FILE=${1:-$ENV_FILE} _existing PROTON_MCP_CONFIG || true)
  fi
  CONFIG_DIR=${PROTON_MCP_CONFIG:-${saved:-$HOME/.config/proton-mcp}}
  CONFIG_DIR=${CONFIG_DIR/#\~/$HOME}
  MAIL_MATRIX="$CONFIG_DIR/mail-auth-matrix.csv"
  TOKEN_MATRIX="$CONFIG_DIR/token-auth-matrix.csv"
  TOKENS_FILE="$CONFIG_DIR/auth_tokens"
  AGENT_TOKEN="$CONFIG_DIR/token"
  OLD_AGENT_TOKEN="$CONFIG_DIR/secrets/token" # its place before; moved once
  RC_SH=$(rc_line sh "$AGENT_TOKEN") RC_FISH=$(rc_line fish "$AGENT_TOKEN")
  RC_PWSH=$(rc_line pwsh "$AGENT_TOKEN")
  OLD_RC_SH=$(rc_line sh "$OLD_AGENT_TOKEN") OLD_RC_FISH=$(rc_line fish "$OLD_AGENT_TOKEN")
}
# rc_line sh|fish|pwsh FILE: the shell line Agents setup adds, reading the
# token from FILE: the path as $HOME (~ for fish) when it is under it, for
# the shell to expand at each start. One line each, so rc_remove finds it.
rc_line() {
  local path=$2
  if [[ $path == "$HOME"/* ]]; then
    # shellcheck disable=SC2016 # $HOME stays literal, for the shell
    if [[ $1 == fish ]]; then path='~'${path#"$HOME"}; else path='$HOME'${path#"$HOME"}; fi
  fi
  case $1 in
    fish) printf 'test -r %s; and set -gx PROTON_MCP_TOKEN (cat %s)' "$path" "$path" ;;
    pwsh)
      # shellcheck disable=SC2016 # $env: stays literal, for PowerShell
      printf 'if (Test-Path "%s") { $env:PROTON_MCP_TOKEN = (Get-Content -Raw "%s").Trim() }' "$path" "$path"
      ;;
    *)
      # shellcheck disable=SC2016 # $(cat) stays literal, for the shell
      printf '[ -r "%s" ] && export PROTON_MCP_TOKEN="$(cat "%s")"' "$path" "$path"
      ;;
  esac
}
set_config /dev/null
TOKEN_NAME_RE='^[a-z0-9][a-z0-9_-]{0,62}$'

# write_secret FILE VALUE: VALUE and a newline into FILE, mode 0600. Never
# shows the value.
write_secret() {
  mkdir -p "$(dirname "$1")"
  (umask 077 && printf '%s\n' "$2" > "$1")
  chmod 600 "$1"
}

# mark OLD NEW: how a record starts, from what was there before and what is
# there now: + made, = unchanged, ~ changed.
mark() {
  if [[ -z $1 ]]; then printf '+'; elif [[ $1 == "$2" ]]; then printf '='; else printf '~'; fi
}

# save_env KEY VALUE: write_env, and its line in the summary.
save_env() {
  local old
  old=$(_existing "$1" || true)
  write_env "$1" "$2"
  record "$(mark "$old" "$2") $1" "$PWD/$ENV_FILE"
}

# image_id IMAGE: its id, or nothing when there is no such image.
image_id() { docker image inspect --format '{{.Id}}' "$1" 2>/dev/null || true; }

# in_list WORD ITEM...: whether WORD is one of the items.
in_list() {
  local word=$1 item
  shift
  for item in "$@"; do [[ $item == "$word" ]] && return 0; done
  return 1
}

# token_names: the names in TOKENS_FILE, one per line.
token_names() {
  [[ -f $TOKENS_FILE ]] || return 0
  sed -n 's/^[[:space:]]*\([^#=[:space:]][^=]*\)=.*/\1/p' "$TOKENS_FILE" | sed 's/[[:space:]]*$//'
}

# token_value NAME: its value from TOKENS_FILE.
token_value() {
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$TOKENS_FILE" | head -n 1
}

# token_rights NAME: what the token matrix gives NAME, for a list: each
# sender column it has a value in, with that value.
token_rights() {
  local line out="" i
  local -a columns cells
  [[ -f $TOKEN_MATRIX ]] || { printf 'no token matrix yet'; return; }
  mapfile -t columns < <(csv_cells "$(head -n 1 "$TOKEN_MATRIX")")
  while IFS= read -r line || [[ -n $line ]]; do
    mapfile -t cells < <(csv_cells "$line")
    [[ ${cells[0]:-} == "$1" ]] || continue
    for (( i = 1; i < ${#columns[@]}; i++ )); do
      if [[ -n ${cells[i]:-} && ${cells[i]} != "-" ]]; then
        out+="${out:+ · }as ${columns[i]}: ${cells[i]}"
      fi
    done
    printf '%s' "${out:-may do nothing yet}"
    return
  done < <(tail -n +2 "$TOKEN_MATRIX")
  printf 'no row in the token matrix yet'
}

# replace_token_line NAME LINE: NAME's line in TOKENS_FILE becomes
# LINE; an empty LINE deletes it.
replace_token_line() {
  local tmp line
  tmp=$(mktemp)
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^[[:space:]]*$1[[:space:]]*= ]]; then
      [[ -n $2 ]] && printf '%s\n' "$2"
    else
      printf '%s\n' "$line"
    fi
  done < "$TOKENS_FILE" > "$tmp"
  cat "$tmp" > "$TOKENS_FILE"
  rm -f "$tmp"
}

# tokens_diff LINE...: what is about to change in TOKENS_FILE, as diff_lines
# lines. Names only, never a value.
tokens_diff() {
  tool_start "$TOKENS_FILE"
  printf '%s\n' "$@" | diff_lines
  tool_end
}

# rename_matrix_row NAME NEW: NAME's row in the token matrix gets NEW as its
# name; an empty NEW deletes the row. Shows the change before it writes it.
rename_matrix_row() {
  local tmp line cells diff=()
  [[ -f $TOKEN_MATRIX ]] || return 0
  tmp=$(mktemp)
  {
    head -n 1 "$TOKEN_MATRIX"
    while IFS= read -r line || [[ -n $line ]]; do
      mapfile -t cells < <(csv_cells "$line")
      if [[ ${cells[0]:-} == "$1" ]]; then
        if [[ -n $2 ]]; then
          diff+=("~ $1 → $2" "  - $line" "  + $2,${line#*,}")
          printf '%s,%s\n' "$2" "${line#*,}"
        else
          diff+=("- $line")
        fi
      else
        printf '%s\n' "$line"
      fi
    done < <(tail -n +2 "$TOKEN_MATRIX")
  } > "$tmp"
  if (( ${#diff[@]} )); then
    tool_start "$TOKEN_MATRIX"
    printf '%s\n' "${diff[@]}" | diff_lines
    tool_end
    cat "$tmp" > "$TOKEN_MATRIX"
    done_ "updated" "$TOKEN_MATRIX"
    if [[ -n $2 ]]; then record "~ row $1 → $2" "$TOKEN_MATRIX"; else record "- row $1" "$TOKEN_MATRIX"; fi
  fi
  rm -f "$tmp"
}

# ask_names "prompt" DEFAULT [ONE]: token names into add, each a-z, 0-9, -
# and _, none taken yet. ONE: exactly one name. Asks again until they are.
ask_names() {
  local prompt=$1 default=$2 one=${3:-} given n bad taken known
  mapfile -t known < <(token_names)
  while true; do
    TOKEN_NAMES=""
    ask TOKEN_NAMES "$prompt${default:+ (Enter: $default)}" || { error "no answer"; exit 1; }
    TOKEN_NAMES=${TOKEN_NAMES:-$default}
    read -r -a given <<<"$TOKEN_NAMES"
    if (( ! ${#given[@]} )) && [[ -z $one ]]; then return 0; fi
    bad="" taken=""
    for n in "${given[@]}"; do
      [[ $n =~ $TOKEN_NAME_RE ]] || bad+=" $n"
      if in_list "$n" "${known[@]}" "${add[@]}"; then taken+=" $n"; fi
    done
    if [[ -n $bad ]]; then error "a name is a-z, 0-9, - and _:$bad"; continue; fi
    if [[ -n $taken ]]; then error "already a token:$taken"; continue; fi
    if [[ -n $one && ${#given[@]} -ne 1 ]]; then error "one name, please"; continue; fi
    add+=("${given[@]}")
    return 0
  done
}

# csv_cells LINE: the cells of one matrix line, trimmed, one per line.
csv_cells() {
  local cell
  IFS=',' read -r -a _cells <<<"$1"
  for cell in "${_cells[@]}"; do
    cell=${cell#"${cell%%[![:space:]]*}"}
    printf '%s\n' "${cell%"${cell##*[![:space:]]}"}"
  done
}

# matrix_senders: the sender rows of the mail matrix.
matrix_senders() {
  local line
  tail -n +2 "$MAIL_MATRIX" | while IFS= read -r line || [[ -n $line ]]; do
    [[ -n ${line//[[:space:]]/} ]] && csv_cells "$line" | head -n 1
  done
}

# matrix_recipients: the exact-address columns of the mail matrix: not
# *@domain, not *.
matrix_recipients() {
  csv_cells "$(head -n 1 "$MAIL_MATRIX")" | tail -n +2 | grep -v '^\*' || true
}

# sender_reads FROM ADDRESS: whether the mail matrix gives FROM read for
# ADDRESS, in a column that matches it: the address, its *@domain, or *.
sender_reads() {
  local line cell i from=${1,,} address=${2,,}
  local -a columns cells
  mapfile -t columns < <(csv_cells "$(head -n 1 "$MAIL_MATRIX")")
  while IFS= read -r line || [[ -n $line ]]; do
    mapfile -t cells < <(csv_cells "$line")
    cell=${cells[0]:-}
    [[ ${cell,,} == "$from" ]] || continue
    for (( i = 1; i < ${#columns[@]}; i++ )); do
      case ${columns[i],,} in
        '*' | "$address" | "*@${address##*@}") ;;
        *) continue ;;
      esac
      cell=${cells[i]:-}
      cell=${cell//[[:space:]]/}
      if [[ $cell == '*' || "+${cell,,}+" == *"+read+"* ]]; then return 0; fi
    done
  done < <(tail -n +2 "$MAIL_MATRIX")
  return 1
}

# token_cells NAME: what the token matrix gives NAME, a line per sender and
# value: the sender, a tab, then send, folder:ro or folder:rw. A *@domain
# column counts for each of the mail matrix's rows in that domain.
token_cells() {
  local line row part domain i
  local -a columns cells
  [[ -f $TOKEN_MATRIX ]] || return 0
  mapfile -t columns < <(csv_cells "$(head -n 1 "$TOKEN_MATRIX")")
  tail -n +2 "$TOKEN_MATRIX" | while IFS= read -r line || [[ -n $line ]]; do
    mapfile -t cells < <(csv_cells "$line")
    [[ ${cells[0]:-} == "$1" ]] || continue
    for (( i = 1; i < ${#columns[@]}; i++ )); do
      [[ -n ${cells[i]:-} && ${cells[i]} != "-" ]] || continue
      if [[ ${columns[i]} == '*@'* ]]; then
        domain=${columns[i]#\*@}
        matrix_senders | while IFS= read -r row; do
          if [[ ${row,,} == *"@${domain,,}" ]]; then printf '%s\n' "${row,,}"; fi
        done
      else
        printf '%s\n' "${columns[i],,}"
      fi | while IFS= read -r row; do
        csv_cells "${cells[i]//+/,}" | while IFS= read -r part; do
          if [[ -n $part ]]; then printf '%s\t%s\n' "$row" "$part"; fi
        done
      done
    done
  done
}

# token_senders NAME: the senders NAME may send as: those it has send for.
token_senders() {
  token_cells "$1" | awk -F'\t' 'tolower($2) == "send" && !seen[$1]++ { print $1 }'
}

# token_reads NAME FOLDER: the senders NAME reads FOLDER as: those it has
# FOLDER:ro, FOLDER:rw, *:ro or *:rw for.
token_reads() {
  token_cells "$1" | awk -F'\t' -v folder="$2" '
    tolower($2) ~ /:[ \t]*r[ow]$/ {
      # As the server reads it: the suffix in any case, spaces around the
      # colon. A space and a tab, not [[:space:]]: an old mawk has no classes.
      name = $2
      sub(/[ \t]*:[ \t]*[Rr][OoWw]$/, "", name)
      inbox = toupper(folder) == "INBOX" && toupper(name) == "INBOX"
      if ((name == "*" || name == folder || inbox) && !seen[$1]++) print $1
    }'
}

# edit_file FILE: VS Code when it is installed, else $VISUAL, $EDITOR or nano.
edit_file() {
  if command -v code >/dev/null 2>&1; then
    step "Opens $1 in VS Code: save and close the tab to go on."
    code --wait "$1"
  else
    step "Opens $1 in ${VISUAL:-${EDITOR:-nano}}: save and quit to go on."
    "${VISUAL:-${EDITOR:-nano}}" "$1"
  fi
}

# in_image ARGS...: the MCP server's image with the config and secrets
# mounted read-only, as the owner of the files, like compose runs it.
in_image() {
  docker run --rm --user "$(id -u):$(id -g)" \
    -v "$CONFIG_DIR:/etc/proton-mcp:ro" -v "$CONFIG_DIR:/run/secrets:ro" \
    "$@"
}

# validate mail|token: the server's own loader over the matrix; prints the
# matrix, or the error with its file, row and column.
validate() {
  if [[ $1 == mail ]]; then
    in_image --entrypoint python "$MCP_IMAGE" -c '
import sys
from proton_mcp.matrix import MatrixError, load_mail_matrix, render_mail_matrix
try:
    print(render_mail_matrix(load_mail_matrix("/etc/proton-mcp/mail-auth-matrix.csv")))
except MatrixError as error:
    sys.exit(f"proton-mcp: {error}")'
  else
    in_image "$MCP_IMAGE" matrix show token
  fi
}

# edit_until_valid mail|token FILE: offers to edit FILE, then validates it,
# and offers the editor again until it loads.
edit_until_valid() {
  local kind=$1 file=$2 out
  while true; do
    if out=$(validate "$kind" 2>&1); then
      tool_start "$file"
      printf '%s\n' "$out" | sed 's/^/  /'
      tool_end
      done_ "valid" "$file"
      return 0
    fi
    error "${out##*proton-mcp: }"
    if (( YES )) || ! want "Edit $file again?"; then return 1; fi
    edit_file "$file"
  done
}

# MCP_CLIENT: a JSON-RPC call to the server, run inside the mcp container.
# The token's value is read there, from /run/secrets/auth_tokens, so it never
# shows on this machine's command line or screen.
# Arguments: token name, tool, arguments as JSON, and what to print: text
# (the tool's answer) or newest (uid, subject and sender of the newest mail).
MCP_CLIENT='
import json, re, sys, urllib.request
name, tool, args, out = sys.argv[1:5]
token = ""
for line in open("/run/secrets/auth_tokens", encoding="utf-8"):
    key, _, value = line.strip().partition("=")
    if key.strip() == name:
        token = value.strip()
body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                   "params": {"name": tool, "arguments": json.loads(args)}}).encode()
request = urllib.request.Request("http://127.0.0.1:8080/mcp", body, {
    "Authorization": "Bearer " + token, "Content-Type": "application/json",
    "Accept": "application/json, text/event-stream"})
response = json.load(urllib.request.urlopen(request, timeout=90))
if "error" in response:
    sys.exit(response["error"].get("message", "the server answered an error"))
result = response["result"]
text = result["content"][0]["text"]
if result.get("isError"):
    sys.exit(text)
if out == "newest":
    found = re.search(r"\n(\[.*\])\n", text, re.S)
    mails = json.loads(found.group(1)) if found else []
    if mails:
        print(mails[0]["uid"], mails[0]["subject"], ", ".join(mails[0]["from"]), sep="\t")
else:
    print(text)
'

# mcp_call NAME TOOL ARGS_JSON [text|newest]
mcp_call() {
  docker compose exec -T server python -c "$MCP_CLIENT" "$1" "$2" "$3" "${4:-text}"
}

# may_send_to NAME FROM TO: whether token NAME may send as FROM to TO: send
# in the token's cell for FROM, and send for TO in FROM's row.
may_send_to() {
  local out
  out=$(docker compose exec -T server python -m proton_mcp check "$1" "$2" "$3" 2>/dev/null) || return 1
  [[ $out == allowed:* ]]
}

# The lines Agents setup adds to a startup file (RC_SH, RC_FISH and RC_PWSH,
# from set_config), and --uninstall takes out again, word for word.
RC_COMMENT="# proton-mcp: the token your agents send, from its install.sh"
# The lines before, when the token was in secrets/ (OLD_RC_SH and
# OLD_RC_FISH, from set_config): rewritten once, and still taken out by
# --uninstall.

# The login shell's name: which startup files a login reads depends on it.
TOKEN_SHELL=${SHELL:-sh}
TOKEN_SHELL=${TOKEN_SHELL##*/}

# token_files: the startup files PROTON_MCP_TOKEN can be set in, as
# "file|what reads it", one per line: ~/.profile and the login shell's own
# file always, the others when they exist.
token_files() {
  local zdot=${ZDOTDIR:-$HOME} config=${XDG_CONFIG_HOME:-$HOME/.config} f what own=""
  case $TOKEN_SHELL in
    zsh) own=$zdot/.zprofile ;;
    fish) own=$config/fish/config.fish ;;
    pwsh) own=$config/powershell/profile.ps1 ;;
  esac
  if token_at_login "$HOME/.profile"; then
    printf '%s|%s\n' "$HOME/.profile" "at login, for desktop apps too"
  else
    printf '%s|%s\n' "$HOME/.profile" "not read by your $TOKEN_SHELL login"
  fi
  while IFS='|' read -r f what; do
    if [[ -f $f || $f == "$own" ]]; then printf '%s|%s\n' "$f" "$what"; fi
  done <<EOF
$zdot/.zprofile|at a zsh login
$zdot/.zshenv|every zsh
$zdot/.zshrc|a zsh terminal
$HOME/.bash_profile|at a bash login
$HOME/.bashrc|a bash terminal
$config/fish/config.fish|every fish
$config/powershell/profile.ps1|every PowerShell
$config/powershell/Microsoft.PowerShell_profile.ps1|a PowerShell console
EOF
}

# token_paths: the files of token_files, one per line.
token_paths() { token_files | cut -d'|' -f1; }

# token_at_login FILE: whether this login shell reads FILE at login, so
# every app inherits what it sets, not only a terminal. zsh reads ~/.profile
# only when its own files do, and bash only without a ~/.bash_profile that
# leaves it out.
token_at_login() {
  local zdot=${ZDOTDIR:-$HOME} first
  # A line that sources ~/.profile: a comment that names it is none.
  local sources='^[^#]*(\.|source)[[:space:]].*\.profile'
  case $TOKEN_SHELL:${1##*/} in
    zsh:.zprofile | zsh:.zshenv | bash:.bash_profile | fish:config.fish) return 0 ;;
    pwsh:profile.ps1 | pwsh:Microsoft.PowerShell_profile.ps1) return 0 ;;
    zsh:.profile) grep -Eqs "$sources" "$zdot/.zprofile" "$zdot/.zshenv" ;;
    bash:.profile)
      # bash reads the first of these that exists, and ~/.profile after both.
      first=$HOME/.bash_profile
      [[ -e $first ]] || first=$HOME/.bash_login
      [[ ! -e $first ]] || grep -Eqs "$sources" "$first"
      ;;
    zsh:* | bash:* | fish:* | pwsh:*) return 1 ;;
    *:.profile) return 0 ;;
    *) return 1 ;;
  esac
}

# token_in_terminal FILE: whether a new terminal of this shell reads FILE.
token_in_terminal() {
  case $TOKEN_SHELL:${1##*/} in
    zsh:.zshenv | zsh:.zshrc | bash:.bashrc | fish:config.fish) return 0 ;;
    pwsh:profile.ps1 | pwsh:Microsoft.PowerShell_profile.ps1) return 0 ;;
  esac
  return 1
}

# token_login_file: the first of token_files this login reads, the one the
# list ticks; ~/.profile when it reads none.
token_login_file() {
  local f
  while IFS= read -r f; do
    if token_at_login "$f"; then printf '%s' "$f"; return 0; fi
  done < <(token_paths)
  printf '%s' "$HOME/.profile"
}

# token_set_in: the startup files that name PROTON_MCP_TOKEN outside a
# comment, one per line.
token_set_in() {
  local f
  while IFS= read -r f; do
    if grep -qs '^[^#]*PROTON_MCP_TOKEN' "$f"; then printf '%s\n' "$f"; fi
  done < <(token_paths)
}

# token_env: whether a shell sets PROTON_MCP_TOKEN: this one, or a startup
# file that names it.
token_env() { [[ -n ${PROTON_MCP_TOKEN:-} || -n $(token_set_in) ]]; }

# What finish says to do first: a login file only counts after a new login.
TOKEN_NEXT="Open a new terminal, so your agents get the token."

# token_file_setup: checks that a login sets PROTON_MCP_TOKEN, and otherwise
# asks which startup files should. It never moves or links a file: its own
# line in a file this login does not read only gets a warning.
token_file_setup() {
  local f what label line login set_in=() at_login="" ours="" items=() files=()
  local written=0 terminal=0 relogin=0
  if [[ ! -s $AGENT_TOKEN ]]; then
    note "no token in $(tilde "$AGENT_TOKEN") yet"
    return 0
  fi
  login=$(token_login_file)
  mapfile -t set_in < <(token_set_in)
  for f in ${set_in[@]+"${set_in[@]}"}; do
    if token_at_login "$f"; then at_login=$f; break; fi
  done
  if [[ -n $at_login ]]; then
    done_ "set" "PROTON_MCP_TOKEN: $(tilde "$at_login") sets it at login"
    record "= PROTON_MCP_TOKEN" "$at_login"
    return 0
  fi
  # Only a line of this installer's counts here: a mention in another
  # shell's file, or in a comment, sets nothing.
  for f in ${set_in[@]+"${set_in[@]}"}; do
    if grep -qsxF -- "$RC_COMMENT" "$f"; then ours=$f; break; fi
  done
  if [[ -n $ours ]]; then
    warn "PROTON_MCP_TOKEN is only set in $(tilde "$ours"), which your login does not read: apps started from the desktop don't get it"
    notice "Set it in $(tilde "$login") instead, yourself: nothing is moved for you."
    SKIPPED+=("PROTON_MCP_TOKEN: set it in $(tilde "$login") instead of $(tilde "$ours")")
    record "= PROTON_MCP_TOKEN" "$ours"
    return 0
  fi
  if [[ -n ${PROTON_MCP_TOKEN:-} ]]; then
    done_ "set" "PROTON_MCP_TOKEN: your shell sets it"
    record "= PROTON_MCP_TOKEN" "your shell"
    return 0
  fi
  if (( ! YES )); then
    while IFS='|' read -r f what; do
      files+=("$f")
      # shellcheck disable=SC2088 # the label the list shows, not a path
      if [[ $f == "$login" ]]; then items+=("$(tilde "$f")|$what"); else items+=("$(tilde "$f")|$what|off"); fi
    done < <(token_files)
    note "Each file you tick gets a line that reads the token from $(tilde "$AGENT_TOKEN")."
    choose_many "Where to set PROTON_MCP_TOKEN?" "${items[@]}" || PICKED=()
    for f in "${files[@]}"; do
      label=$(tilde "$f")
      in_list "$label" ${PICKED[@]+"${PICKED[@]}"} || continue
      case $f in
        *.fish) line=$RC_FISH ;;
        *.ps1) line=$RC_PWSH ;;
        *) line=$RC_SH ;;
      esac
      tool_start "$label"
      printf '+ %s\n' "$RC_COMMENT" "$line" | diff_lines
      tool_end
      mkdir -p "$(dirname "$f")"
      printf '\n%s\n%s\n' "$RC_COMMENT" "$line" >>"$f"
      done_ "added" "PROTON_MCP_TOKEN to $label"
      record "+ PROTON_MCP_TOKEN" "$f"
      written=1
      if token_in_terminal "$f"; then terminal=1
      elif token_at_login "$f"; then relogin=1
      else
        warn "your $TOKEN_SHELL does not read $label: the line there sets nothing for it"
        SKIPPED+=("PROTON_MCP_TOKEN: your $TOKEN_SHELL does not read $label, set it in $(tilde "$login")")
      fi
    done
    # A new terminal is enough when one of its files got the line.
    if (( relogin && ! terminal )); then
      TOKEN_NEXT="Log out and in again, so your agents get the token."
    elif (( written && ! terminal )); then
      TOKEN_NEXT="Set PROTON_MCP_TOKEN in $(tilde "$login"): your agents can't log in without it."
    fi
  fi
  if (( ! written )); then
    warn "PROTON_MCP_TOKEN is not set: your agents can't log in without it"
    SKIPPED+=("PROTON_MCP_TOKEN: export it in $(tilde "$login") from $(tilde "$AGENT_TOKEN")")
  fi
}

# The agents the Agents stage can connect, by the name used below.
AGENTS=(claude opencode copilot)
OPENCODE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
COPILOT_CONFIG="$HOME/.copilot/mcp-config.json"

# agent_label NAME: the agent's name to show.
agent_label() {
  case $1 in
    claude) printf 'Claude Code' ;;
    opencode) printf 'opencode' ;;
    copilot) printf 'GitHub Copilot CLI' ;;
  esac
}

# agent_found NAME: whether the agent is installed on this machine.
agent_found() {
  case $1 in
    claude | opencode) command -v "$1" >/dev/null 2>&1 ;;
    copilot) [[ -d $HOME/.copilot ]] ;;
  esac
}

# agent_config NAME: the file that holds the agent's MCP servers.
agent_config() {
  case $1 in
    claude) printf '%s' "$HOME/.claude.json" ;;
    opencode)
      if [[ -f $OPENCODE_DIR/opencode.json ]]; then printf '%s' "$OPENCODE_DIR/opencode.json"
      else printf '%s' "$OPENCODE_DIR/opencode.jsonc"; fi
      ;;
    copilot) printf '%s' "$COPILOT_CONFIG" ;;
  esac
}

# agent_has NAME: whether the agent already has a proton server.
agent_has() {
  case $1 in
    claude) claude mcp get proton >/dev/null 2>&1 ;;
    # Not on a // comment line: a proton entry that is commented out is
    # none. One inside a /* */ block still counts: a known limit. The last
    # grep reads to the end, so the first is never cut off.
    *)
      grep -vs '^[[:space:]]*//' "$(agent_config "$1")" |
        grep '"proton"[[:space:]]*:' >/dev/null
      ;;
  esac
}

# agent_add NAME: adds the proton server to the agent. Each reads the token
# from PROTON_MCP_TOKEN when it connects: the configs name it, never hold it.
agent_add() {
  local file out
  case $1 in
    claude)
      # shellcheck disable=SC2016 # ${PROTON_MCP_TOKEN} is for Claude Code to expand
      claude mcp add --scope user --transport http proton "$URL" \
        --header 'Authorization: Bearer ${PROTON_MCP_TOKEN}' >/dev/null
      ;;
    opencode)
      (cd "$HOME" && opencode mcp add --global proton --url "$URL" \
        --header 'Authorization=Bearer {env:PROTON_MCP_TOKEN}') >/dev/null
      ;;
    copilot)
      # No Copilot command adds a server: the JSON goes through the mcp
      # image's Python, in and out on stdin and stdout, so the host needs
      # neither python3 nor jq, and Docker no shared folder.
      file=$COPILOT_CONFIG
      [[ -s $file ]] || printf '{}\n' >"$file"
      out=$(docker run --rm -i --entrypoint python "$MCP_IMAGE" -c '
import json, sys

config = json.load(sys.stdin)
config.setdefault("mcpServers", {})["proton"] = {
    "type": "http",
    "url": sys.argv[1],
    "headers": {"Authorization": "Bearer ${PROTON_MCP_TOKEN}"},
    "tools": ["*"],
}
print(json.dumps(config, indent=2))
' "$URL" <"$file") || return 1
      # Written in place, so a symlinked config keeps its link.
      printf '%s\n' "$out" >"$file"
      ;;
  esac
}

# agent_remove NAME: takes the proton server out of the agent's config.
# opencode has no command for it, so its JSON goes through the mcp image's
# Python, as Copilot's does: the image must still be there. When it fails
# for a reason worth telling, AGENT_WHY holds it.
AGENT_WHY=""
agent_remove() {
  local file key out
  AGENT_WHY=""
  case $1 in
    # The user scope, where agent_add puts it, else whichever scope has it.
    claude)
      claude mcp remove --scope user proton >/dev/null 2>&1 ||
        claude mcp remove proton >/dev/null 2>&1 || return 1
      # Out of one scope, another can still hold it: once more, then say so.
      if agent_has claude; then claude mcp remove proton >/dev/null 2>&1 || true; fi
      if agent_has claude; then
        AGENT_WHY="another scope still has it: run claude mcp remove proton --scope local, or project"
        return 1
      fi
      ;;
    opencode | copilot)
      file=$(agent_config "$1")
      if [[ $1 == opencode ]]; then key=mcp; else key=mcpServers; fi
      # A config with comments or trailing commas is not rewritten: that
      # would drop them. Python leaves with 3 then.
      out=$(docker run --rm -i --entrypoint python "$MCP_IMAGE" -c '
import json, sys

try:
    config = json.load(sys.stdin)
except ValueError:
    sys.exit(3)
config.get(sys.argv[1], {}).pop("proton", None)
print(json.dumps(config, indent=2))
' "$key" <"$file" 2>/dev/null) || {
        if [[ $? == 3 ]]; then
          AGENT_WHY="$(tilde "$file") has comments or trailing commas: take the proton entry out by hand"
        fi
        return 1
      }
      # Written in place, so a symlinked config keeps its link.
      printf '%s\n' "$out" >"$file"
      ;;
  esac
}

# agents_menu: the Agents stage's list, built like the tokens one. Every
# installed agent is in it: one that is not connected starts ticked, and
# Enter connects it; a connected one is ticked to reconnect or remove it.
agents_menu() {
  local a label config items=() found=() connected=() ticked=() changes=()
  for a in "${AGENTS[@]}"; do
    label=$(agent_label "$a")
    if ! agent_found "$a"; then
      note "$label is not installed"
      record "$label" "not installed"
      continue
    fi
    found+=("$a")
    if agent_has "$a"; then
      connected+=("$a")
      items+=("$a|$label · connected in $(tilde "$(agent_config "$a")")|off")
    else
      items+=("$a|$label · not connected")
    fi
  done
  if (( ! ${#found[@]} )); then return 0; fi
  if (( YES )); then
    PICKED=()
  else
    choose_many "Which agents to connect or change?" "${items[@]}" || PICKED=()
  fi
  # Kept apart: each choose_one below sets PICKED again.
  ticked=(${PICKED[@]+"${PICKED[@]}"})
  for a in "${found[@]}"; do
    label=$(agent_label "$a") config=$(agent_config "$a")
    if ! in_list "$a" ${connected[@]+"${connected[@]}"}; then
      if ! in_list "$a" ${ticked[@]+"${ticked[@]}"}; then
        changes+=("> $label: not connected")
        record "$label" "not connected"
      elif agent_add "$a"; then
        changes+=("+ $label: $(tilde "$config")")
        record "+ $label" "$config"
      else
        warn "could not connect $label"
        changes+=("! $label: could not connect")
        SKIPPED+=("$label: add $URL with the header Authorization: Bearer \$PROTON_MCP_TOKEN")
      fi
      continue
    fi
    if ! in_list "$a" ${ticked[@]+"${ticked[@]}"}; then
      changes+=("= $label: $(tilde "$config")")
      record "= $label" "$config"
      continue
    fi
    choose_one "What to do with $label?" \
      "reconnect|remove it and add it again, for $URL" \
      "remove|take proton out of $(tilde "$config")" \
      "keep|leave it as it is" || PICKED_ONE=keep
    case $PICKED_ONE in
      reconnect)
        if ! agent_remove "$a"; then
          warn "could not remove proton from $label${AGENT_WHY:+: $AGENT_WHY}"
          changes+=("= $label: $(tilde "$config")")
          SKIPPED+=("$label: remove the proton server from $(tilde "$config"), then run ./install.sh")
        elif agent_add "$a"; then
          changes+=("~ $label: connected again")
          record "~ $label" "$config"
        else
          warn "could not connect $label again: it is removed"
          changes+=("- $label")
          record "- $label" "$config"
          SKIPPED+=("$label: add $URL with the header Authorization: Bearer \$PROTON_MCP_TOKEN")
        fi
        ;;
      remove)
        if ! confirm "Remove proton from $label?"; then
          changes+=("= $label: $(tilde "$config")")
          record "= $label" "$config"
        elif agent_remove "$a"; then
          changes+=("- $label")
          record "- $label" "$config"
        else
          warn "could not remove proton from $label${AGENT_WHY:+: $AGENT_WHY}"
          changes+=("= $label: $(tilde "$config")")
          SKIPPED+=("$label: remove the proton server from $(tilde "$config")")
        fi
        ;;
      *)
        changes+=("= $label: $(tilde "$config")")
        record "= $label" "$config"
        ;;
    esac
  done
  tool_start "proton in your agents"
  printf '%s\n' "${changes[@]}" | diff_lines
  tool_end
}

# command_step COMMAND "what it does": a command to type, bold, indented
# under the line that says to type it.
command_step() { printf '    %s•%s %s%s%s: %s\n' "$DIM" "$RESET" "$BOLD" "$1" "$RESET" "$2"; }

# want_hint "question" "hint": as want, with the hint dim on a line of its
# own under the question, and the cursor back after [Y/n] for the answer.
want_hint() {
  local reply="" column cols
  _LIST_ENDED=0
  if (( YES )); then
    _took "$1 [Y/n]" yes
    printf '    %s%s%s\n' "$DIM" "$2" "$RESET"
    return 0
  fi
  # "  ? " + the question + " [Y/n] ", then one more: the answer's column.
  column=$(( ${#1} + 12 ))
  cols=$(tput cols 2>/dev/null || true)
  # A line that wraps, or wide characters, put the cursor elsewhere: then
  # the hint goes inline, after the question.
  if (( column > ${cols:-80} || ${#2} + 4 > ${cols:-80} )) || [[ $1 == *[![:ascii:]]* ]]; then
    want "$1$(printf '%s %s%s%s%s' "$RESET" "$DIM" "$2" "$RESET" "$QUESTION")"
    return
  fi
  printf '  %s? %s [Y/n]%s \n    %s%s%s\033[1A\033[%dG' \
    "$QUESTION" "$1" "$RESET" "$DIM" "$2" "$RESET" "$column"
  read -r reply || true
  printf '\n'
  [[ ! "$reply" =~ ^[Nn] ]]
}

# val TEXT: a value or command to type, in the brand's Primary (#AE97F7):
# the question colour, without its bold.
val() { printf '%s%s%s' "${QUESTION#"$BOLD"}" "$1" "${QUESTION:+$RESET}"; }

# location: where proton-mcp goes, run from GitHub. $PROTON_MCP_DIR, or a
# list. Sets ROOT.
location() {
  local where=""
  if [[ -n "${PROTON_MCP_DIR:-}" ]]; then
    where=$PROTON_MCP_DIR
    note "PROTON_MCP_DIR is set."
  else
    # shellcheck disable=SC2088 # the labels the list shows, not paths
    choose_one "Where should proton-mcp go?" \
      "$(tilde "$DEFAULT_DIR")|the default: press Enter" \
      "~/.local/share/proton-mcp|" \
      "somewhere else|you type a folder" || exit 1
    case "$PICKED_ONE" in
      "somewhere else")
        ask where "Folder:" || where=""
        [[ -n "$where" ]] || { error "no folder given"; exit 1; }
        ;;
      *) where=$PICKED_ONE ;;
    esac
  fi
  [[ "$where" == "~"* ]] && where="$HOME${where#\~}"
  # The secrets and matrices live here, so not relative to the current folder.
  [[ "$where" == /* ]] || where="$PWD/$where"
  # realpath -m is GNU's: macOS has no -m, so the path as typed then.
  ROOT=$(realpath -m "$where" 2>/dev/null) || ROOT=${where%/}
  done_ "using" "$(tilde "$ROOT")"
  record "folder" "$ROOT"
}

# latest_tag: the tag of the latest release, from where GitHub redirects
# releases/latest to: no API, so no token and no rate limit.
latest_tag() {
  local url
  url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$RELEASES/latest") || return 1
  [[ $url == */releases/tag/v* ]] || return 1
  printf '%s' "${url##*/}"
}

# sha256_of FILE: its sha256, with sha256sum or, on macOS, shasum.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# own_files DIR: the files in DIR that are the installation's own, not its
# release's, one path per line relative to DIR: what FILES, the list every
# release carries, does not name; in a git checkout from an earlier install,
# what git does not track; otherwise what KEEP names. .env, an override of
# compose.yaml, notes: whatever the person put there.
own_files() {
  local dir=$1 f
  if [[ -f $dir/FILES ]]; then
    # One collation for sort and comm alike, whatever the machine's locale.
    (cd "$dir" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort) \
      | LC_ALL=C comm -23 - <(LC_ALL=C sort "$dir/FILES")
  elif [[ -e $dir/.git ]]; then
    # Names with an accent as they are, not quoted.
    git -C "$dir" -c core.quotePath=false ls-files --others
  else
    for f in "${KEEP[@]}"; do
      if [[ -e $dir/$f ]]; then (cd "$dir" && find "$f" \( -type f -o -type l \)); fi
    done
  fi
}

# checkout_unsafe DIR: why the git checkout in DIR must not be replaced by a
# release, when it must not: a worktree, changes to its tracked files, or
# commits that exist nowhere else; or no git here to tell. Files git does
# not track are no reason: fetch carries them over.
checkout_unsafe() {
  if [[ -f $1/.git ]]; then printf 'a git worktree'; return 0; fi
  if ! command -v git >/dev/null 2>&1; then
    printf 'a git checkout, and without git there is no telling what is yours'
    return 0
  fi
  if [[ -n $(git -C "$1" status --porcelain --untracked-files=no 2>/dev/null) ]]; then
    printf 'a git checkout with uncommitted changes'; return 0
  fi
  if [[ -n $(git -C "$1" log --branches --not --remotes --oneline 2>/dev/null) ]]; then
    printf 'a git checkout with unpushed commits'; return 0
  fi
  return 1
}

# fetch DIR: put a release of proton-mcp in DIR: PROTON_MCP_VERSION's, or
# the latest. Nothing changes when DIR holds that release already. The
# download is checked against its checksum, unpacked beside DIR, and only
# then takes DIR's place, with DIR's own files carried over (own_files), so
# files a release drops go and a failed download leaves DIR as it was. Where
# the new release ships a file of that name itself, the release's wins and
# yours stays beside it as <name>.local (or .local.2 and on, where that is
# taken), which a warning names. A git
# checkout there from an earlier install is replaced the same way, unless it
# holds work of its own.
fetch() {
  local dir="$1" tag have="" tmp f why kept=0 own="" git_local mine n made="+"
  # A checkout there is a repository of its own, whatever a git hook hands
  # down: its GIT_DIR, GIT_INDEX_FILE and the rest would override `git -C`
  # and point at the repository being committed. The settings of `git -c`
  # stay. Not with mapfile: under `curl | bash`, mapfile makes bash lose a
  # key typed at the next prompt. The names hold no space.
  # shellcheck disable=SC2207
  git_local=($(git rev-parse --local-env-vars 2>/dev/null | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)' || true))
  unset "${git_local[@]}" git_local
  if [[ -n ${PROTON_MCP_VERSION:-} ]]; then
    tag=v${PROTON_MCP_VERSION#v}
    note "PROTON_MCP_VERSION is set."
  elif ! tag=$(latest_tag); then
    error "can't find the latest release at $RELEASES"
    return 1
  fi
  [[ -f $dir/VERSION ]] && have=$(<"$dir/VERSION")
  if [[ $have == "$tag" && ! -e $dir/.git ]]; then
    done_ "up to date" "$tag in $(tilde "$dir")"
    record "= $tag" "$dir"
    return 0
  fi
  if [[ -e $dir ]] && ! is_install "$dir" && [[ -n $(ls -A "$dir" 2>/dev/null) ]]; then
    error "$(tilde "$dir") exists and isn't proton-mcp"
    return 1
  fi
  if [[ -e $dir/.git ]] && why=$(checkout_unsafe "$dir"); then
    error "$(tilde "$dir") is $why: run ./install.sh there instead"
    return 1
  fi
  mkdir -p "$(dirname "$dir")"
  tmp=$(mktemp -d "${dir%/}.download.XXXXXX")
  if ! curl -fsSL -o "$tmp/$ASSET" "$RELEASES/download/$tag/$ASSET" \
      || ! curl -fsSL -o "$tmp/$ASSET.sha256" "$RELEASES/download/$tag/$ASSET.sha256"; then
    rm -rf "$tmp"
    error "can't download $tag from $RELEASES"
    return 1
  fi
  if [[ $(sha256_of "$tmp/$ASSET") != "$(cut -d' ' -f1 "$tmp/$ASSET.sha256")" ]]; then
    rm -rf "$tmp"
    error "$ASSET of $tag doesn't match its checksum: nothing changed"
    return 1
  fi
  done_ "checked" "$ASSET of $tag against its sha256"
  if ! tar -xzf "$tmp/$ASSET" -C "$tmp" || ! is_install "$tmp/proton-mcp"; then
    rm -rf "$tmp"
    error "can't unpack $ASSET of $tag"
    return 1
  fi
  # Each step from here to the swap is checked by hand: the caller tests
  # fetch's status, which turns set -e off. find first: it fails on a folder
  # it can't read, which own_files may pass over.
  # A string, read line by line, and not mapfile: see above. A name of the
  # person's own may hold a space.
  if [[ -d $dir ]] && ! { find "$dir/" >/dev/null && own=$(own_files "$dir"); }; then
    rm -rf "$tmp"
    error "can't list your own files in $(tilde "$dir"): nothing changed"
    return 1
  fi
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    if [[ -e $tmp/proton-mcp/$f || -L $tmp/proton-mcp/$f ]]; then
      # A name neither the release nor a file of the person's own holds.
      mine=$f.local n=1
      while [[ -e $dir/$mine || -L $dir/$mine || -e $tmp/proton-mcp/$mine || -L $tmp/proton-mcp/$mine ]]; do
        n=$((n + 1)) mine=$f.local.$n
      done
      if ! cp -Pp "$dir/$f" "$tmp/proton-mcp/$mine"; then
        rm -rf "$tmp"
        error "can't copy your $f to the new release: nothing changed"
        return 1
      fi
      warn "$f: $tag ships its own, so yours is $mine now"
      kept=$((kept + 1))
      continue
    fi
    if ! mkdir -p "$(dirname "$tmp/proton-mcp/$f")" || ! cp -Pp "$dir/$f" "$tmp/proton-mcp/$f"; then
      rm -rf "$tmp"
      error "can't copy your $f to the new release: nothing changed"
      return 1
    fi
    kept=$((kept + 1))
  done <<<"$own"
  if (( kept )); then done_ "kept" "$kept file$( ((kept == 1)) || printf s) of your own"; fi
  # An install without a VERSION, such as a git checkout, is replaced too.
  if is_install "$dir"; then made="~"; fi
  if [[ -e $dir ]] && ! mv "$dir" "$tmp/old"; then
    if [[ -e $tmp/old ]]; then # a part of it got there: maybe the only copy
      error "can't move all of $(tilde "$dir") away for $tag: the rest is in $(tilde "$tmp/old"), move it back"
      return 1
    fi
    rm -rf "$tmp"
    error "can't move $(tilde "$dir") away for $tag: nothing changed"
    return 1
  fi
  if ! mv "$tmp/proton-mcp" "$dir"; then
    # The old folder back, unless something is in its place: mv would put it
    # inside that.
    if [[ -e $tmp/old || -L $tmp/old ]] && { [[ -e $dir ]] || ! mv "$tmp/old" "$dir"; }; then
      error "can't put $tag in $(tilde "$dir"): your old folder is $(tilde "$tmp/old"), move it back"
      return 1
    fi
    rm -rf "$tmp"
    error "can't put $tag in $(tilde "$dir"): nothing changed"
    return 1
  fi
  rm -rf "$tmp"
  if [[ -n $have ]]; then
    done_ "updated" "$have → $tag in $(tilde "$dir")"
    record "~ updated" "$have → $tag"
  else
    done_ "installed" "proton-mcp $tag → $(tilde "$dir")"
    record "$made installed" "$tag in $dir"
  fi
}

# config_unsafe: why CONFIG_DIR is not proton-mcp's own folder, when it is
# not: a path that holds more (/, $HOME, ~/.config), or other files than the
# matrices, the secrets, the agent token and secrets/, their place before.
# Nothing removes it or changes its mode then.
config_unsafe() {
  local d=${CONFIG_DIR%/} f
  case $d in
    "" | / | "$HOME" | "$HOME/.config" | "${XDG_CONFIG_HOME:-$HOME/.config}") ;;
    /*)
      for f in "$d"/* "$d"/.[!.]*; do
        [[ -e $f ]] || continue
        case ${f##*/} in
          mail-auth-matrix.csv | token-auth-matrix.csv | proton_address | \
            proton_bridge_password | auth_tokens | token | secrets) ;;
          *) printf 'it holds %s, not proton-mcp'"'"'s' "${f##*/}"; return 0 ;;
        esac
      done
      return 1
      ;;
  esac
  printf 'not a folder of its own'
  return 0
}

# move_config: the matrices and secrets of an older install, in the
# checkout's config/ and secrets/ or in CONFIG_DIR/secrets/, moved into
# CONFIG_DIR once; then the secrets' names before renamed to the new ones. Compose finds CONFIG_DIR
# through PROTON_MCP_CONFIG in .env when it is not the default.
move_config() {
  local f old new pair rc rcs=()
  local why stale=()
  mkdir -p "$CONFIG_DIR"
  if why=$(config_unsafe); then
    refused "$(tilde "$CONFIG_DIR") keeps its mode: $why"
  else
    chmod 700 "$CONFIG_DIR"
  fi
  if [[ -n ${PROTON_MCP_CONFIG:-} ]]; then save_env PROTON_MCP_CONFIG "$CONFIG_DIR"; fi
  for f in config/mail-auth-matrix.csv config/token-auth-matrix.csv secrets/* \
      "$CONFIG_DIR"/secrets/*; do
    [[ -f $f ]] || continue
    old=$(tilde "$f") new=$CONFIG_DIR/${f##*/}
    if [[ ! -e $new ]]; then
      mv "$f" "$new"
      chmod 600 "$new"
      done_ "moved" "$old to $(tilde "$new")"
      record "~ $(tilde "$new")" "was $old"
    else
      stale+=("$old")
    fi
  done
  if (( ${#stale[@]} )); then
    # Old copies of what CONFIG_DIR holds already: one line, and how to go.
    warn "old copies stay: ${stale[*]}"
    SKIPPED+=("old copies, already in $(tilde "$CONFIG_DIR"): rm ${stale[*]}")
  fi
  rmdir secrets "$CONFIG_DIR/secrets" 2>/dev/null || true
  mapfile -t rcs < <(token_paths)
  for rc in "${rcs[@]}"; do
    if grep -qsxF -e "$OLD_RC_SH" -e "$OLD_RC_FISH" -- "$rc"; then
      tool_start "$(tilde "$rc")"
      rc_update_diff "$rc" | diff_lines
      tool_end
      rc_update "$rc"
      done_ "updated" "PROTON_MCP_TOKEN in $(tilde "$rc"): reads $(tilde "$AGENT_TOKEN")"
      record "~ PROTON_MCP_TOKEN" "$rc"
    fi
  done
  for f in "${rcs[@]}"; do
    if grep -qsF -- "${OLD_AGENT_TOKEN#"$HOME"/}" "$f"; then
      warn "$(tilde "$f") reads $(tilde "$OLD_AGENT_TOKEN"): change it to $(tilde "$AGENT_TOKEN")"
      SKIPPED+=("PROTON_MCP_TOKEN: $(tilde "$f") reads $(tilde "$OLD_AGENT_TOKEN"), now $(tilde "$AGENT_TOKEN")")
    fi
  done
  for pair in bridge_username:proton_address proton_mail_username:proton_address \
      bridge_password:proton_bridge_password proton_mail_password:proton_bridge_password \
      mcp_tokens:auth_tokens; do
    old=$CONFIG_DIR/${pair%%:*} new=$CONFIG_DIR/${pair#*:}
    if [[ -e $old && ! -e $new ]]; then
      mv "$old" "$new"
      done_ "renamed" "$(tilde "$old") to $(tilde "$new")"
      record "~ $(tilde "$new")" "was $(tilde "$old")"
    fi
  done
}

# logs_hint: where to see the running logs, Docker Desktop a link to click.
logs_hint() {
  local desktop="Docker Desktop"
  if (( LINKS )); then
    desktop=$'\e]8;;docker-desktop://dashboard/logs?appId=proton-mcp\e\\'"Docker Desktop"$'\e]8;;\e\\'
  fi
  # Plain text under done_'s label, as a line that goes with it.
  _LIST_ENDED=0
  printf '    %s\n' "See the running logs in $desktop," "or run: $(val "docker compose logs -f")"
}

# vault_has VOLUME: whether Bridge's keychain is in VOLUME. Never creates
# it: docker run would, without compose's labels.
vault_has() {
  docker volume inspect "$1" >/dev/null 2>&1 || return 1
  docker run --rm -v "$1:/vault:ro" --entrypoint test "$MAIL_IMAGE" -f /vault/.password-store/.gpg-id 2>/dev/null
}

# authenticated: Bridge is signed in to Proton: its keychain is in the vault.
authenticated() { vault_has "$VAULT"; }

# ── --uninstall ───────────────────────────────────────────────────────────
# use_root: work in ROOT, with compose pointed at src/compose.yaml, which
# reads src/.env.
use_root() {
  cd "$ROOT" || exit 1
  export COMPOSE_FILE="$ROOT/src/compose.yaml"
}

# installed_at: the installation folder, when one is found: this one, the
# stack's (compose labels its containers with it), PROTON_MCP_DIR's or the
# default.
installed_at() {
  local d stack pd=${PROTON_MCP_DIR:-}
  stack=$(docker ps -a --filter "label=com.docker.compose.project=$PROJECT" \
    --format '{{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null | head -n 1 || true)
  # Compose's working folder is src/, where compose.yaml is.
  for d in "$ROOT" "${stack%/src}" "${pd/#\~/$HOME}" "$DEFAULT_DIR"; do
    if [[ -n $d ]] && is_install "$d"; then
      printf '%s' "$d"
      return 0
    fi
  done
  return 0
}

# folder_unsafe DIR: why DIR must stay, when it must: a git worktree, or a
# checkout with work that exists nowhere else.
folder_unsafe() {
  if [[ $1 != /* || $1 == "$HOME" || $1 == / ]]; then printf 'not a folder to remove'; return 0; fi
  if [[ -f $1/.git ]]; then printf 'a git worktree'; return 0; fi
  if [[ -d $1/.git ]]; then
    if [[ -n $(git -C "$1" status --porcelain 2>/dev/null) ]]; then printf 'uncommitted changes'; return 0; fi
    if [[ -n $(git -C "$1" log --branches --not --remotes --oneline 2>/dev/null) ]]; then printf 'unpushed commits'; return 0; fi
  fi
  return 1
}

# rc_own LINE: whether LINE is one Agents setup adds under RC_COMMENT, now or
# before.
rc_own() {
  case $1 in "$RC_SH" | "$RC_FISH" | "$RC_PWSH" | "$OLD_RC_SH" | "$OLD_RC_FISH") return 0 ;; esac
  return 1
}

# rc_remove_diff FILE: the lines rc_remove takes out of FILE, for diff_lines.
rc_remove_diff() {
  local line ours=0
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line == "$RC_COMMENT" ]]; then printf -- '- %s\n' "$line"; ours=1; continue; fi
    if (( ours )) && rc_own "$line"; then printf -- '- %s\n' "$line"; fi
    ours=0
  done <"$1"
}

# rc_remove FILE: takes the lines Agents setup added out of FILE, and the
# blank line before them. Written in place, so a symlinked rc keeps its link.
rc_remove() {
  local tmp line blank=0 skip=0
  tmp=$(mktemp)
  while IFS= read -r line || [[ -n $line ]]; do
    if (( skip )); then
      skip=0
      if rc_own "$line"; then continue; fi
    fi
    if [[ $line == "$RC_COMMENT" ]]; then blank=0; skip=1; continue; fi
    if (( blank )); then printf '\n'; blank=0; fi
    if [[ -z $line ]]; then blank=1; else printf '%s\n' "$line"; fi
  done <"$1" >"$tmp"
  if (( blank )); then printf '\n' >>"$tmp"; fi
  cat "$tmp" >"$1"
  rm -f "$tmp"
}

# rc_update_diff FILE: what rc_update changes in FILE, for diff_lines.
rc_update_diff() {
  local line new
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
      "$OLD_RC_SH") new=$RC_SH ;;
      "$OLD_RC_FISH") new=$RC_FISH ;;
      *) continue ;;
    esac
    printf '%s\n' "~ PROTON_MCP_TOKEN" "  - $line" "  + $new"
  done <"$1"
}

# rc_update FILE: the installer's old PROTON_MCP_TOKEN line in FILE, which
# read the token from its place before, rewritten to read it from
# AGENT_TOKEN. Written in place, so a symlinked file keeps its link.
rc_update() {
  local tmp line
  tmp=$(mktemp)
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
      "$OLD_RC_SH") printf '%s\n' "$RC_SH" ;;
      "$OLD_RC_FISH") printf '%s\n' "$RC_FISH" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done <"$1" >"$tmp"
  cat "$tmp" >"$1"
  rm -f "$tmp"
}

# part "question" WHAT [HINT]: whether to remove one part, Enter meaning yes,
# with HINT under the question. A no is recorded as kept.
part() {
  if [[ -n ${3:-} ]]; then
    if want_hint "$1" "$3"; then return 0; fi
  elif want "$1"; then return 0; fi
  record "= kept" "$2"
  return 1
}

# uninstall: one stage, a question per part, then the summary.
uninstall() {
  local dir a label containers networks v vols=() i imgs=() rc rcs=() had_line=0 f files=() why what
  STAGES=("🗑️|Uninstall")
  intro "Removes proton-mcp from this machine." \
    "Asks for each part; Enter removes it, Ctrl-C stops."
  stage "Uninstall"
  plan "Agents, containers, volumes, images, the token and its shell line." \
    "Then the secrets and the installation folder; --yes removes them all."
  dir=$(installed_at)
  if [[ -n $dir ]]; then
    set_config "$dir/src/.env"
    done_ "found" "the installation folder: $(tilde "$dir")"
  else
    note "No installation folder found: only this machine's parts go."
  fi

  # Agents first: opencode's and Copilot's configs go through the mcp image.
  for a in "${AGENTS[@]}"; do
    if ! agent_found "$a" || ! agent_has "$a"; then continue; fi
    label=$(agent_label "$a")
    if part "Remove proton from $label?" "$label"; then
      if agent_remove "$a"; then
        done_ "removed" "proton from $label"
        record "- $label" "$(agent_config "$a")"
      else
        warn "could not remove proton from $label${AGENT_WHY:+: $AGENT_WHY}"
        SKIPPED+=("$label: remove the proton server from $(tilde "$(agent_config "$a")")")
      fi
    fi
  done

  containers=$(docker ps -aq --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null || true)
  networks=$(docker network ls -q --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null || true)
  if [[ -n $containers$networks ]]; then
    if part "Remove the containers and networks?" "containers"; then
      # shellcheck disable=SC2086 # one id per word
      [[ -z $containers ]] || docker rm -f $containers >/dev/null
      # shellcheck disable=SC2086 # one id per word
      [[ -z $networks ]] || docker network rm $networks >/dev/null
      done_ "removed" "the containers and networks"
      record "- containers" "$PROJECT"
    fi
  else
    note "No containers."
  fi

  for v in "$VAULT" "${PROJECT}_mcp-state" "$OLD_VAULT"; do
    if docker volume inspect "$v" >/dev/null 2>&1; then vols+=("$v"); fi
  done
  if (( ${#vols[@]} )); then
    if part "Remove the volumes?" "volumes" "Bridge's Proton login is in $VAULT"; then
      if docker volume rm "${vols[@]}" >/dev/null 2>&1; then
        done_ "removed" "${vols[*]}"
        record "- volumes" "${vols[*]}"
      else
        warn "the volumes are in use: remove the containers first"
        record "= kept" "volumes, in use"
      fi
    fi
  else
    note "No volumes."
  fi

  for i in "$MAIL_IMAGE" "$MCP_IMAGE" "$PROXY_IMAGE"; do
    if docker image inspect "$i" >/dev/null 2>&1; then imgs+=("$i"); fi
  done
  if (( ${#imgs[@]} )); then
    if part "Remove the images?" "images"; then
      if docker image rm "${imgs[@]}" >/dev/null 2>&1; then
        done_ "removed" "${imgs[*]}"
        record "- images" "${imgs[*]}"
      else
        warn "the images are in use: remove the containers first"
        record "= kept" "images, in use"
      fi
    fi
  else
    note "No images."
  fi

  if [[ -d $CONFIG_DIR ]] && why=$(config_unsafe); then
    refused "keeps $(tilde "$CONFIG_DIR"): $why"
    record "= kept" "$CONFIG_DIR: $why"
  elif [[ -d $CONFIG_DIR ]]; then
    if part "Remove $(tilde "$CONFIG_DIR")?" "$CONFIG_DIR" \
        "your auth matrices, the secrets and the agent token"; then
      rm -rf -- "$CONFIG_DIR"
      done_ "removed" "$(tilde "$CONFIG_DIR")"
      record "- config" "$CONFIG_DIR"
    fi
  else
    note "No $(tilde "$CONFIG_DIR")."
  fi

  if [[ -e $OLD_AGENT_TOKEN ]]; then
    if part "Remove the token file $(tilde "$OLD_AGENT_TOKEN")?" "$OLD_AGENT_TOKEN"; then
      rm -f "$OLD_AGENT_TOKEN"
      rmdir "$(dirname "$OLD_AGENT_TOKEN")" 2>/dev/null || true
      done_ "removed" "$(tilde "$OLD_AGENT_TOKEN")"
      record "- token" "$OLD_AGENT_TOKEN"
    fi
  fi

  # Read first: part asks on stdin, which a loop over token_paths would take.
  mapfile -t rcs < <(token_paths)
  for rc in "${rcs[@]}"; do
    grep -qsxF -- "$RC_COMMENT" "$rc" || continue
    had_line=1
    tool_start "$(tilde "$rc")"
    rc_remove_diff "$rc" | diff_lines
    tool_end
    if part "Remove the PROTON_MCP_TOKEN line from $(tilde "$rc")?" "$rc"; then
      rc_remove "$rc"
      done_ "removed" "the PROTON_MCP_TOKEN line from $(tilde "$rc")"
      record "- PROTON_MCP_TOKEN" "$rc"
    fi
  done
  if (( ! had_line )); then
    if token_env; then
      note "PROTON_MCP_TOKEN is set elsewhere, not by this installer: left alone."
    else
      note "No PROTON_MCP_TOKEN line."
    fi
  fi

  if [[ -n $dir ]]; then
    for f in secrets config/mail-auth-matrix.csv config/token-auth-matrix.csv .env src/.env; do
      if [[ -e $dir/$f ]]; then files+=("$f"); fi
    done
    # .env is an older install's, src/.env today's.
    case ${files[*]} in
      .env | src/.env) what=${files[*]} ;;
      ".env src/.env") what=".env and src/.env" ;;
      *) what="an older install's secrets/, matrices and .env" ;;
    esac
    if (( ${#files[@]} )); then
      if part "Remove $what from $(tilde "$dir")?" "$dir: $what"; then
        (cd "$dir" && rm -rf -- "${files[@]}")
        done_ "removed" "${files[*]}"
        record "- $what" "$dir"
      fi
    fi
    if why=$(folder_unsafe "$dir"); then
      refused "keeps $(tilde "$dir"): $why"
      record "= kept" "$dir: $why"
    elif part "Remove the installation folder $(tilde "$dir")?" "$dir"; then
      # Bash has read run already, so this script can go with its folder.
      cd "$HOME"
      rm -rf -- "$dir"
      done_ "removed" "$(tilde "$dir")"
      record "- installation folder" "$dir"
    fi
  fi
  done_stage
  finish "Install it again: the curl line in its README, or ./install.sh in a clone."
}

run() {

start "$@"
# Docker's own "What's next" hints: the Start stage says it in its own words.
export DOCKER_CLI_HINTS=false
if (( UNINSTALL )); then
  uninstall
  return
fi
piped=0
if [[ -n $ROOT ]]; then
  use_root
  set_config
else
  # From GitHub: the download comes after Prerequisites.
  piped=1
  STAGES=("${STAGES[0]}" "📍|Location" "⬇️|Download" "${STAGES[@]:1}")
fi

intro "Sets up Proton Mail Bridge and the MCP server on this machine." \
  "Asks before it changes anything; Ctrl-C stops it."

# ── 1 ─────────────────────────────────────────────────────────────────────
stage "Prerequisites"
tools=(docker openssl curl)
# A release download is unpacked with tar and checked with sha256sum, or
# shasum on macOS.
if (( piped )); then
  tools+=(tar)
  command -v sha256sum >/dev/null 2>&1 || tools+=(shasum)
fi
needs=$(printf '%s, ' "${tools[@]:1:${#tools[@]}-2}")
plan "Checks for Docker with Compose, ${needs%, } and ${tools[-1]}." "Checks that port $PORT is free."
missing=0
for tool in "${tools[@]}"; do
  if command -v "$tool" >/dev/null 2>&1; then
    done_ "found" "$tool"
    record "$tool" "$(command -v "$tool")"
  else
    error "$tool not found: install it, then run this again"
    missing=1
  fi
done
if (( ! missing )); then
  if docker compose version >/dev/null 2>&1; then
    done_ "found" "docker compose $(docker compose version --short 2>/dev/null)"
    record "docker compose" "$(docker compose version --short 2>/dev/null)"
  else
    error "docker compose not found: install the Compose plugin"
    missing=1
  fi
  if docker info >/dev/null 2>&1; then
    done_ "running" "the Docker daemon"
    arch=$(docker info --format '{{.Architecture}}' 2>/dev/null || true)
    if [[ $arch == x86_64 ]]; then
      done_ "amd64" "Proton Mail Bridge runs natively"
    else
      warn "$arch: Proton Mail Bridge is built for amd64 only, so it runs emulated"
    fi
  else
    error "the Docker daemon is not running: start it, then run this again"
    missing=1
  fi
fi
if (( missing )); then exit 1; fi
running=0
if [[ -n $(docker compose -p "$PROJECT" ps -q --status running 2>/dev/null) ]]; then
  running=1
  done_ "port $PORT" "held by this stack"
elif (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null; then
  error "port $PORT is in use by something else: stop it, then run this again"
  exit 1
else
  done_ "port $PORT" "free"
fi
(( piped )) || move_config
if command -v code >/dev/null 2>&1; then
  done_ "found" "code: auth matrices will open in VS Code"
  record "code" "$(command -v code)"
else
  done_ "found" "${VISUAL:-${EDITOR:-nano}}: auth matrices will open in it"
  record "${VISUAL:-${EDITOR:-nano}}" "editor"
fi
# Last: the one question of this stage.
if (( running )); then
  done_ "running" "proton-mcp: Start restarts it on the new images either way"
  # Two more spaces: the question goes with the line above it.
  printf '  '
  if confirm "Stop proton-mcp now?"; then
    docker compose -p "$PROJECT" stop
    done_ "stopped" "proton-mcp"
    record "~ stopped" "proton-mcp"
  else
    record "= running" "proton-mcp"
  fi
fi
done_stage

if (( piped )); then
  stage "Location"
  plan "Picks where proton-mcp lives." \
    "Your secrets and auth matrices are in $(tilde "$CONFIG_DIR"), outside it."
  location
  done_stage

  stage "Download"
  plan "Gets the ${PROTON_MCP_VERSION:+v${PROTON_MCP_VERSION#v} }release of proton-mcp${PROTON_MCP_VERSION:- that is the latest} from GitHub." \
    "Checks it against its sha256, and keeps .env." \
    "An up-to-date one stays as it is."
  fetch "$ROOT" || exit 1
  LINK_ROOT=$ROOT
  use_root
  set_config
  move_config
  done_stage
fi

# ── 2 ─────────────────────────────────────────────────────────────────────
stage "Images"
plan "Builds the images of Proton Mail Bridge, the MCP server and its proxy." "The Bridge package is checked against Proton's signing key."
images=("$MAIL_IMAGE" "$MCP_IMAGE" "$PROXY_IMAGE") ids=()
for i in "${!images[@]}"; do ids[i]=$(image_id "${images[i]}"); done
if want_hint "Build from cache?" "fast; select no for the latest Debian packages"; then
  docker compose build
  how="docker image"
else
  docker compose build --no-cache --pull
  how="docker image, no cache"
fi
done_ "built" "$MAIL_IMAGE, $MCP_IMAGE and $PROXY_IMAGE"
for i in "${!images[@]}"; do
  record "$(mark "${ids[i]}" "$(image_id "${images[i]}")") ${images[i]}" "$how"
done
done_stage

# ── 3 ─────────────────────────────────────────────────────────────────────
stage "Proton Mail credentials"
plan "Proton Bridge authenticates once, with your own password and 2FA." \
  "proton-mcp-server uses your Proton address with a generated Bridge password." \
  "Saved in the $VAULT volume and in $(tilde "$CONFIG_DIR") (mode 0600)." \
  "This installer never shows them."
# The volume was named bridge-vault before: its authentication moves over, so
# nobody has to authenticate again, also into an empty mail-vault that a
# plain `docker compose up` made. The old one stays, for docker volume rm.
if vault_has "$OLD_VAULT" && ! vault_has "$VAULT"; then
  docker compose stop mail >/dev/null 2>&1 || true
  if ! docker volume inspect "$VAULT" >/dev/null 2>&1; then
    docker volume create --label com.docker.compose.project=proton-mcp \
      --label com.docker.compose.volume=mail-vault "$VAULT" >/dev/null
  fi
  docker run --rm --user 0 -v "$OLD_VAULT:/from:ro" -v "$VAULT:/to" \
    --entrypoint cp "$MAIL_IMAGE" -a /from/. /to/
  done_ "moved" "$OLD_VAULT to $VAULT"
  record "~ moved $OLD_VAULT" "$VAULT"
fi
login=1
signed_in=0
if authenticated; then signed_in=1; fi
if (( signed_in )) && [[ -s $CONFIG_DIR/proton_address && -s $CONFIG_DIR/proton_bridge_password ]]; then
  done_ "authenticated" "Proton Bridge's keychain is in $VAULT"
  if want "Keep the current Bridge login?"; then
    login=0
    record "= authenticated" "$VAULT"
    record "= proton_address" "$CONFIG_DIR/proton_address"
    record "= proton_bridge_password" "$CONFIG_DIR/proton_bridge_password"
  fi
elif (( YES )); then
  login=0
  if (( signed_in )); then
    warn "Proton Bridge is authenticated, but its credentials are not in $(tilde "$CONFIG_DIR")"
  else
    warn "Proton Mail Bridge is not set up yet"
  fi
  record "not set up" "$VAULT"
  SKIPPED+=("Proton Mail credentials: run ./install.sh without --yes")
fi
if (( login )); then
  notice "Proton Mail Bridge's own shell opens."
  printf '  %sType these, one by one:%s\n' "$BOLD" "$RESET"
  if (( signed_in )); then
    command_step login "not needed, Bridge is already signed in to Proton"
  else
    command_step login "signs in with your Proton address, password and 2FA code"
  fi
  command_step info "shows your Proton address and the generated Bridge password, note both down!"
  command_step exit "back here"
  pause "Press Enter to open Proton Mail Bridge's shell"
  docker compose stop mail >/dev/null 2>&1 || true
  docker compose run --rm mail init
  done_ "authenticated" "Proton Mail Bridge"
  if (( signed_in )); then record "authenticated" "$VAULT"; else record "+ authenticated" "$VAULT"; fi
  PROTON_ADDRESS="" PROTON_BRIDGE_PASSWORD=""
  until [[ $PROTON_ADDRESS == *@*.* ]]; do
    ask PROTON_ADDRESS "Proton address:" || exit 1
  done
  until [[ -n $PROTON_BRIDGE_PASSWORD ]]; do
    ask_secret PROTON_BRIDGE_PASSWORD "Generated Bridge password (noted down from last step):" || exit 1
  done
  address_mark=$(mark "$(cat "$CONFIG_DIR/proton_address" 2>/dev/null || true)" "$PROTON_ADDRESS")
  password_mark=$(mark "$(cat "$CONFIG_DIR/proton_bridge_password" 2>/dev/null || true)" "$PROTON_BRIDGE_PASSWORD")
  write_secret "$CONFIG_DIR/proton_address" "$PROTON_ADDRESS"
  write_secret "$CONFIG_DIR/proton_bridge_password" "$PROTON_BRIDGE_PASSWORD"
  unset PROTON_BRIDGE_PASSWORD
  done_ "wrote" "$(tilde "$CONFIG_DIR")/proton_address, proton_bridge_password"
  record "$address_mark proton_address" "$CONFIG_DIR/proton_address"
  record "$password_mark proton_bridge_password" "$CONFIG_DIR/proton_bridge_password"
fi
# In every run until it is gone, not only in the one that moved it.
if docker volume inspect "$OLD_VAULT" >/dev/null 2>&1 && authenticated; then
  SKIPPED+=("old volume, once all works: docker volume rm $OLD_VAULT")
fi
done_stage

# ── 4 ─────────────────────────────────────────────────────────────────────
stage "Agent MCP credentials"
plan "Agents log in to the MCP server with these tokens." \
  "Bearer tokens: one per agent, inbox or client, as you like." \
  "Tick a token to give it a new value, rename it or delete it; tick new to add some." \
  "Writes the one this machine's agents use to $(tilde "$AGENT_TOKEN")."
mapfile -t existing < <(token_names)
same=()   # diff_lines lines for the tokens left as they are
add=()    # names to add
if (( ! ${#existing[@]} )); then
  if (( YES )); then
    add=(agents)
  else
    ask_names "Token names (space-separated):" agents
  fi
else
  items=()
  for n in "${existing[@]}"; do items+=("$n|$(token_rights "$n")|off"); done
  items+=("+ new|add tokens|off")
  if (( YES )); then
    PICKED=()
  else
    choose_many "Which auth tokens to change?" "${items[@]}" || PICKED=()
  fi
  # Kept apart: each choose_one below sets PICKED again.
  ticked=(${PICKED[@]+"${PICKED[@]}"})
  for n in "${existing[@]}"; do
    if ! in_list "$n" ${ticked[@]+"${ticked[@]}"}; then same+=("= $n"); continue; fi
    choose_one "What to do with token $n?" \
      "rotate|a new random value: its clients need the new one" \
      "rename|a new name, same value and rights" \
      "delete|remove it, and its row in the token matrix" \
      "keep|leave it as it is" || PICKED_ONE=keep
    case $PICKED_ONE in
      rotate)
        tokens_diff "~ $n: a new random value"
        if confirm "Rotate token $n, so its clients stop working until they have the new value?"; then
          replace_token_line "$n" "$n=$(openssl rand -hex 32)"
          record "~ token $n" "$TOKENS_FILE"
        else
          same+=("= $n")
        fi ;;
      rename)
        ask_names "New name for $n:" "" 1
        to=${add[0]}; add=("${add[@]:1}")
        tokens_diff "~ $n → $to"
        replace_token_line "$n" "$to=$(token_value "$n")"
        rename_matrix_row "$n" "$to"
        record "~ token $n → $to" "$TOKENS_FILE" ;;
      delete)
        tokens_diff "- $n"
        if confirm "Delete token $n, so its clients stop working?"; then
          replace_token_line "$n" ""
          rename_matrix_row "$n" ""
          record "- token $n" "$TOKENS_FILE"
        else
          same+=("= $n")
        fi ;;
      *) same+=("= $n") ;;
    esac
  done
  if in_list "+ new" ${ticked[@]+"${ticked[@]}"}; then ask_names "New token names (space-separated):" ""; fi
  # The server needs at least one token: deleting the last asks for another.
  mapfile -t left < <(token_names)
  if (( ! ${#left[@]} && ! ${#add[@]} )); then
    warn "no token left: the server needs at least one"
    if (( YES )); then add=(agents); else ask_names "Token names (space-separated):" agents; fi
  fi
fi
if (( ${#add[@]} )); then
  lines=("${add[@]/#/+ }")
  tokens_diff "${lines[@]/%/: a new random value}"
  (umask 077 && touch "$TOKENS_FILE")
  for n in "${add[@]}"; do
    printf '%s=%s\n' "$n" "$(openssl rand -hex 32)" >> "$TOKENS_FILE"
    record "+ token $n" "$TOKENS_FILE"
  done
fi
chmod 600 "$TOKENS_FILE" 2>/dev/null || true
if (( ${#same[@]} )); then tokens_diff "${same[@]}"; fi
mapfile -t all_tokens < <(token_names)
if (( ! ${#all_tokens[@]} )); then
  warn "no tokens: no agent can use the server"
  SKIPPED+=("tokens: run ./install.sh and add one")
  rm -f "$AGENT_TOKEN"
else
  current=""
  for n in "${all_tokens[@]}"; do
    if [[ -s $AGENT_TOKEN && $(token_value "$n") == "$(cat "$AGENT_TOKEN")" ]]; then current=$n; fi
  done
  if (( YES )) && [[ -n $current ]]; then
    PICKED_ONE=$current
  elif (( YES )); then
    PICKED_ONE=${all_tokens[0]}
  else
    items=()
    if [[ -n $current ]] && (( ${#all_tokens[@]} == 1 )); then
      items+=("$current|the only one they can use now")
    elif [[ -n $current ]]; then
      items+=("$current|the one they use now")
    fi
    for n in "${all_tokens[@]}"; do [[ $n == "$current" ]] || items+=("$n|$(token_rights "$n")"); done
    choose_one "Which token do this machine's agents use?" "${items[@]}" || exit 1
  fi
  if [[ $PICKED_ONE == "$current" && $(token_value "$current") == "$(cat "$AGENT_TOKEN" 2>/dev/null)" ]]; then
    done_ "kept" "$(tilde "$AGENT_TOKEN"): token $PICKED_ONE"
    record "= agents use $PICKED_ONE" "$AGENT_TOKEN"
  else
    if [[ -s $AGENT_TOKEN ]]; then made="~"; else made="+"; fi
    write_secret "$AGENT_TOKEN" "$(token_value "$PICKED_ONE")"
    done_ "wrote" "$(tilde "$AGENT_TOKEN"): token $PICKED_ONE"
    record "$made agents use $PICKED_ONE" "$AGENT_TOKEN"
    notice "Agents setup checks that a new shell sets PROTON_MCP_TOKEN from it."
  fi
fi
done_stage

# ── 5 ─────────────────────────────────────────────────────────────────────
stage "Mail auth matrix"
plan "Says who each sender exchanges mail with: a row per sender, a column per recipient." \
  "A column is an address, $(val '*@domain') or $(val '*') for everyone." \
  "A cell holds $(val read), $(val send) or $(val read+send); $(val '*') is both; $(val -) is nothing." \
  "$(val read) shows the mail between the two; $(val send) lets the sender write to the recipient."
edit=1 before=""
if [[ -f $MAIL_MATRIX ]]; then
  before=$(<"$MAIL_MATRIX")
  if (( YES )); then
    edit=0
  else
    choose_one "Change $MAIL_MATRIX?" \
      "keep|use it as it is" \
      "edit|open it in the editor" || exit 1
    [[ $PICKED_ONE == keep ]] && edit=0
  fi
elif (( YES )); then
  edit=0
  SKIPPED+=("mail matrix: run ./install.sh without --yes")
else
  cp config/mail-auth-matrix.example.csv "$MAIL_MATRIX"
  chmod 600 "$MAIL_MATRIX"
  done_ "copied" "the example to $MAIL_MATRIX"
  step "Replace the example.com addresses with yours."
fi
if (( edit )); then edit_file "$MAIL_MATRIX"; fi
if [[ -f $MAIL_MATRIX ]] && ! edit_until_valid mail "$MAIL_MATRIX"; then
  SKIPPED+=("mail matrix: fix $MAIL_MATRIX, then run ./install.sh")
fi
if [[ -f $MAIL_MATRIX ]]; then record "$(mark "$before" "$(<"$MAIL_MATRIX")") mail matrix" "$MAIL_MATRIX"; fi
done_stage

# ── 6 ─────────────────────────────────────────────────────────────────────
stage "Token auth matrix"
plan "Says what each token may do as each sender: a row per token, a column per sender." \
  "A cell holds $(val folder:ro), $(val folder:rw) and $(val send), joined with $(val +); $(val -) is nothing." \
  "$(val :ro) lists, searches and reads; $(val :rw) also flags, moves and saves drafts; $(val '*:ro') is every folder."
edit=1 before=""
if [[ ! -f $TOKEN_MATRIX ]]; then
  # A column per sender of the mail matrix, for the cells to go in.
  header='token \ sender'
  if [[ -f $MAIL_MATRIX ]]; then
    while IFS= read -r s; do
      if [[ -n $s ]]; then header+=", $s"; fi
    done < <(matrix_senders)
  fi
  (umask 077 && printf '%s\n' "$header" > "$TOKEN_MATRIX")
else
  before=$(<"$TOKEN_MATRIX")
fi
# A new token's row: - in every sender column.
mapfile -t columns < <(csv_cells "$(head -n 1 "$TOKEN_MATRIX")")
empty=""
for (( i = 1; i < ${#columns[@]}; i++ )); do empty+=",-"; done
rows=$(tail -n +2 "$TOKEN_MATRIX" | cut -d, -f1 | sed 's/[[:space:]]//g')
new_rows=()
for n in "${all_tokens[@]}"; do
  grep -qx -- "$n" <<<"$rows" || new_rows+=("$n")
done
if (( ${#new_rows[@]} )); then
  tool_start "$TOKEN_MATRIX"
  for n in "${new_rows[@]}"; do printf '+ %s%s\n' "$n" "$empty"; done | diff_lines
  tool_end
  # A file whose last line has no newline: end it first, or the new row
  # would be glued to that line.
  if [[ -n $(tail -c 1 "$TOKEN_MATRIX") ]]; then printf '\n' >> "$TOKEN_MATRIX"; fi
  for n in "${new_rows[@]}"; do printf '%s%s\n' "$n" "$empty" >> "$TOKEN_MATRIX"; done
  done_ "added" "a row for each new token: it may do nothing until you edit it"
  if (( YES )); then SKIPPED+=("token matrix: give the new tokens their folders and send"); fi
elif (( YES )); then
  edit=0
else
  choose_one "Change $TOKEN_MATRIX?" \
    "keep|use it as it is" \
    "edit|open it in the editor" || exit 1
  [[ $PICKED_ONE == keep ]] && edit=0
fi
if (( edit && ! YES )); then edit_file "$TOKEN_MATRIX"; fi
# The token matrix is checked against the mail matrix: that one first.
if [[ ! -f $MAIL_MATRIX ]] || ! validate mail >/dev/null 2>&1; then
  warn "$MAIL_MATRIX doesn't load yet, and the token matrix is checked against it"
  SKIPPED+=("token matrix: fix $MAIL_MATRIX first, then run ./install.sh")
elif ! edit_until_valid token "$TOKEN_MATRIX"; then
  SKIPPED+=("token matrix: fix $TOKEN_MATRIX, then run ./install.sh")
fi
record "$(mark "$before" "$(<"$TOKEN_MATRIX")") token matrix" "$TOKEN_MATRIX"
done_stage

# ── 7 ─────────────────────────────────────────────────────────────────────
stage "Start"
plan "Starts Proton Mail, the MCP server and its proxy." "Waits for $URL to answer."
ready=1
for f in "$CONFIG_DIR/proton_address" "$CONFIG_DIR/proton_bridge_password" "$TOKENS_FILE" "$MAIL_MATRIX" "$TOKEN_MATRIX"; do
  if [[ ! -s $f ]]; then warn "$f is missing"; ready=0; fi
done
if (( ready )); then
  if [[ $(id -u) != 1000 || $(id -g) != 1000 ]]; then
    save_env PROTON_MCP_UID "$(id -u)"
    save_env PROTON_MCP_GID "$(id -g)"
  fi
  # mail-net's subnet is fixed now: a network made before keeps its old
  # one, and compose won't change it in place, so the stack goes down first.
  want_subnet=$(docker compose config 2>/dev/null | awk '$1 == "-" && $2 == "subnet:" { print $3; exit }' || true)
  have_subnet=$(docker network inspect "${PROJECT}_mail-net" --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}' 2>/dev/null || true)
  if [[ -n $have_subnet && $have_subnet != "$want_subnet" ]]; then
    docker compose down --remove-orphans
  fi
  docker compose up -d --force-recreate --remove-orphans
  code=""
  for _ in $(seq 1 30); do
    code=$(curl -s -o /dev/null -w '%{http_code}' "$URL" || true)
    [[ $code == 401 ]] && break
    sleep 2
  done
  if [[ $code == 401 ]]; then
    done_ "running" "$URL"
    if (( running )); then record "~ running" "$URL"; else record "+ running" "$URL"; fi
    logs_hint
    # Bridge opens IMAP some seconds after its container starts, and refuses
    # every login ("no such user") until it has loaded the account from its
    # vault. A login it still refuses after 30 seconds is wrong; the retries
    # are 5 seconds apart, as each counts toward Bridge's limit on attempts.
    bridge=0 refused=0
    for _ in $(seq 1 45); do
      if out=$(mcp_call "${all_tokens[0]}" list_folders '{}' 2>&1); then bridge=1; break; fi
      if [[ $out == *"Proton Bridge refused the credentials"* ]]; then
        if (( ++refused >= 6 )); then bridge=2; break; fi
        sleep 5
      else
        refused=0
        sleep 2
      fi
    done
    if (( bridge == 1 )); then
      done_ "ready" "Bridge answers through the server"
    elif (( bridge == 2 )); then
      error "Proton Bridge refused the credentials in $(tilde "$CONFIG_DIR"): the address or password is invalid, run Proton Mail credentials again"
      SKIPPED+=("Bridge login: run ./install.sh without --yes, answer no to keep the current Bridge login, and enter what info shows")
    else
      warn "Bridge did not answer within 90 seconds: see docker compose logs mail"
    fi
  else
    error "the MCP server did not answer: its last lines follow"
    docker compose logs --tail 15 server >&2 || true
    exit 1
  fi
else
  SKIPPED+=("start: finish the stages above, then run ./install.sh")
fi
done_stage

# ── 8 ─────────────────────────────────────────────────────────────────────
stage "Test"
plan "Checks the server, then sends a mail to itself and reads it back." \
  "Then offers a test mail out, and waits for one in."
if (( ! ready )); then
  warn "not started: nothing to test"
else
  code=$(curl -s -o /dev/null -w '%{http_code}' "$URL" || true)
  if [[ $code == 401 ]]; then done_ "401" "without a token"; else error "answered $code without a token"; fi
  readers=()
  mapfile -t recipients < <(matrix_recipients)
  for n in "${all_tokens[@]}"; do
    tool_start "token $n"
    if out=$(mcp_call "$n" list_folders '{}' 2>&1); then
      folders=$(sed -n 's/.*"folders": \[\([^]]*\)\].*/\1/p' <<<"$out" | tr -d '"')
      if [[ -n $folders ]]; then done_ "opens" "$folders"; else note "opens no folders"; fi
    else
      warn "list_folders: ${out##*$'\n'}"
    fi
    # From the grid: the senders whose INBOX this token reads.
    mapfile -t inbox < <(token_reads "$n" INBOX)
    if (( ${#inbox[@]} )); then
      readers+=("$n")
      done_ "reads INBOX" "as ${inbox[*]}"
    fi
    sends=0
    while IFS= read -r s; do
      [[ -n $s ]] || continue
      for r in "${recipients[@]}" "$s"; do
        if may_send_to "$n" "$s" "$r"; then
          done_ "sends" "as $s, for example to $r"
          sends=1
          break
        fi
      done
    done < <(token_senders "$n")
    (( sends )) || note "sends as no one"
    tool_end
  done
  record "checks" "401, folders, matrix"

  # Self-test, without a question: a token sends as a sender whose INBOX it
  # reads to that same address, then finds it in INBOX. That takes send in
  # the token's cell, send and read for the sender itself in its own row.
  self="" missing="no token has INBOX:ro or INBOX:rw for a sender"
  for n in ${readers[@]+"${readers[@]}"}; do
    while IFS= read -r s; do
      [[ -n $s ]] || continue
      if ! may_send_to "$n" "$s" "$s"; then
        missing="no token that reads a sender's INBOX may send as it to itself"
      elif ! sender_reads "$s" "$s"; then
        missing="the mail matrix gives $s no read for itself"
      else
        self="$n $s"
        break 2
      fi
    done < <(token_reads "$n" INBOX)
  done
  if (( YES )); then
    note "self-test skipped: --yes sends no mail"
    record "no self-test" "--yes"
  elif [[ -z $self ]]; then
    warn "self-test skipped: $missing"
    record "no self-test" "no sender to itself"
  else
    read -r n s <<<"$self"
    subject="proton-mcp self-test $(date +%H%M%S)"
    args=$(printf '{"sender": "%s", "to": ["%s"], "subject": "%s", "body": "The proton-mcp installer'"'"'s self-test.", "acknowledged": true}' "$s" "$s" "$subject")
    if out=$(mcp_call "$n" send "$args" 2>&1); then
      done_ "sent" "\"$subject\" as $s to itself, token $n"
      got=""
      for _ in $(seq 1 24); do
        sleep 5
        # By its subject: other mail may arrive after it.
        latest=$(mcp_call "$n" search "{\"folder\": \"INBOX\", \"subject\": \"$subject\", \"limit\": 1}" newest 2>/dev/null || true)
        if [[ $latest == *$'\t'"$subject"$'\t'* ]]; then got=1; break; fi
      done
      if [[ -n $got ]]; then
        done_ "received" "\"$subject\" in INBOX"
        record "+ self-test" "$s → $s"
      else
        warn "self-test: \"$subject\" not in INBOX after 2 minutes"
        record "no self-test" "not received"
      fi
    else
      error "${out##*$'\n'}"
      record "no self-test" "send failed"
    fi
  fi

  # Out: a test mail to a configured recipient.
  if confirm "Send a test mail?"; then
    items=()
    for n in "${all_tokens[@]}"; do
      while IFS= read -r s; do
        [[ -n $s ]] || continue
        for r in "${recipients[@]}" "$s"; do
          if may_send_to "$n" "$s" "$r"; then
            items+=("$n $s $r|token $n, from $s to $r")
          fi
        done
      done < <(token_senders "$n")
    done
    if (( ${#items[@]} )); then
      choose_one "Which one?" "${items[@]}" || exit 1
      read -r n s r <<<"$PICKED_ONE"
      args=$(printf '{"sender": "%s", "to": ["%s"], "subject": "proton-mcp test", "body": "A test mail from the proton-mcp installer.", "acknowledged": true}' "$s" "$r")
      if out=$(mcp_call "$n" send "$args" 2>&1); then
        done_ "sent" "${out#sent, }"
        record "+ sent \"proton-mcp test\"" "to $r"
        note "Its audit line, from docker compose logs server:"
        docker compose logs --since 1m server 2>/dev/null | grep '"event": "audit"' | tail -n 1 | sed 's/^[^{]*/  /'
      else
        error "${out##*$'\n'}"
        record "no mail sent" "failed"
      fi
    else
      warn "no token may send to an exact address of the mail matrix"
      record "no mail sent" "no exact recipient"
    fi
  else
    record "no mail sent" "not tested"
  fi

  # In: a mail from outside, picked up through the server.
  if (( ${#readers[@]} )) && confirm "Wait for a mail to you?"; then
    # Only the senders whose INBOX this token reads.
    n=${readers[0]}
    mapfile -t senders < <(token_reads "$n" INBOX)
    items=()
    for s in "${senders[@]}"; do items+=("$s|send a mail to this address"); done
    choose_one "To which address will you send it?" "${items[@]}" || exit 1
    to=$PICKED_ONE
    before=$(mcp_call "$n" list_recent '{"folder": "INBOX", "limit": 1}' newest 2>/dev/null | cut -f1 || true)
    step "Send a mail to $to now, from any account."
    note "Waits up to 3 minutes."
    note "It shows when the mail matrix gives $to read for the address you send from."
    got=""
    for _ in $(seq 1 36); do
      sleep 5
      latest=$(mcp_call "$n" list_recent '{"folder": "INBOX", "limit": 1}' newest 2>/dev/null || true)
      if [[ -n $latest && ${latest%%$'\t'*} != "${before:-}" ]]; then got=$latest; break; fi
    done
    if [[ -n $got ]]; then
      IFS=$'\t' read -r _ subject from <<<"$got"
      done_ "received" "\"$subject\" from $from"
      record "+ received \"$subject\"" "from $from"
    else
      warn "no new mail in INBOX after 3 minutes that token $n may see"
      record "no mail received" "INBOX"
    fi
  else
    record "no mail received" "not tested"
  fi
fi
done_stage

# ── 9 ─────────────────────────────────────────────────────────────────────
stage "Agents setup"
plan "Connects your coding agents to the server: Claude Code, opencode, GitHub Copilot CLI." \
  "Tick a connected agent to reconnect or remove it." \
  "They read the token from PROTON_MCP_TOKEN: checks that a login sets it from $(tilde "$AGENT_TOKEN")."
token_file_setup
agents_menu
done_stage

finish "$TOKEN_NEXT" \
  "Ask your agent: \"What's in my inbox?\"" \
  "Run ./install.sh in $(tilde "$ROOT") again to change tokens, matrices or agents."
}

# Sourced, by the tests, it only defines: run, by bash or `curl | bash`, it
# runs. BASH_SOURCE is empty under `curl | bash`.
if [[ -n ${BASH_SOURCE[0]:-} && ${BASH_SOURCE[0]} != "$0" ]]; then return 0; fi
run "$@"; exit
