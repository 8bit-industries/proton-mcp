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

set -euo pipefail

# bash 4.4 or newer: before it, set -u treats an empty array as unset, and
# macOS's /bin/bash is 3.2. On a Mac, install a newer bash with Homebrew.
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
  printf '✗ this needs bash 4.4 or newer, not %s: on macOS, brew install bash\n' "$BASH_VERSION" >&2
  exit 1
fi

# A UTF-8 locale, so ${#…} counts characters, not bytes, and the box and the
# lists measure emoji right. C.UTF-8 where the locale has none.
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
refused() { _LIST_ENDED=0; printf '  %s! %s%s\n' "$AMBER" "$(links "$1")" "$RESET"; }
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
# box, width_of, tool_start and tool_end are copied from the 8bit actions,
# .github/scripts/box.sh, the box of every 8bit action's log: change them
# there and copy them again.

# box <line> <line> <line> [<line> ...]: the box, sized to its longest line,
# the logo on the left and vertically centred beside the lines, after a
# blank line that sets it apart from what came before.
#
# The logo is five pixel rows of five, drawn two pixel rows to a line of
# text with half blocks (▀ ▄ █), so it can sit half a line lower: centred
# to within half a pixel whatever the number of lines. Three lines draw it
# at the top, as  █▀█ / ██▀██ / ▀▀▀▀▀.
box() {
  local pixels=(01110 01010 11111 11011 11111)
  local rows=$(($# > 3 ? $# : 3)) width=0 line rule i pad len mark
  local offset top bottom x t b
  for line in "$@"; do
    len=$(width_of "$line")
    if [ "$len" -gt "$width" ]; then width=$len; fi
  done
  # Blank pixel rows above the logo: half of what the lines leave over.
  offset=$(((rows * 2 - ${#pixels[@]}) / 2))
  printf -v rule '%*s' $((width + 11)) ''
  printf '\n╭%s╮\n' "${rule// /─}"
  for ((i = 0; i < rows; i++)); do
    top=$((i * 2 - offset)) bottom=$((i * 2 + 1 - offset)) mark=""
    for ((x = 0; x < 5; x++)); do
      t=0 b=0
      if [ "$top" -ge 0 ] && [ "$top" -lt "${#pixels[@]}" ]; then t=${pixels[top]:x:1}; fi
      if [ "$bottom" -ge 0 ] && [ "$bottom" -lt "${#pixels[@]}" ]; then b=${pixels[bottom]:x:1}; fi
      case "$t$b" in
        11) mark+="█" ;;
        10) mark+="▀" ;;
        01) mark+="▄" ;;
        *) mark+=" " ;;
      esac
    done
    line="${*:i+1:1}"
    len=$(width_of "$line")
    pad=$((width - len))
    # The cursor move only where the terminal reads escape codes (not
    # TERM=dumb), and the box fits it: on a narrower one its lines wrap, and
    # a border moved to its column would land on the wrapped row.
    if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && { [ -z "${_box_cols:-}" ] || [ "$((width + 13))" -le "$_box_cols" ]; }; then
      # On a terminal the right border goes to its column by a cursor move
      # (CSI G), so it stays straight where the terminal draws an emoji
      # narrower or wider than width_of counts it. CSI K then clears the
      # rest of the row, so nothing left on the screen shows beside it.
      printf '│  %s  %s%*s  \e[%dG│\e[K\n' "$mark" "$line" "$pad" '' $((width + 13))
    else
      printf '│  %s  %s%*s  │\n' "$mark" "$line" "$pad" ''
    fi
  done
  printf '╰%s╯\n' "${rule// /─}"
}

# _WIDE: the characters below U+1F000 a terminal always draws as an emoji,
# two columns wide (Unicode's Emoji_Presentation), such as ✅ ❌ ⭐ ⌛.
_WIDE="⌚⌛⏩⏪⏫⏬⏰⏳◽◾☔☕♈♉♊♋♌♍♎♏♐♑♒♓♿⚓⚡⚪⚫⚽⚾⛄⛅⛎⛔⛪⛲⛳⛵⛺⛽✅✊✋✨❌❎❓❔❕❗➕➖➗➰➿⬛⬜⭐⭕"
# _TEXT: the characters from U+1F000 a terminal draws as text unless a
# variation selector follows (🕹️ 🛡️ 🗂️); any other from there is always an emoji.
_TEXT="🅰🅱🅾🅿🈂🈷🌡🌤🌥🌦🌧🌨🌩🌪🌫🌬🌶🍽🎖🎗🎙🎚🎛🎞🎟🏋🏌🏍🏎🏔🏕🏖🏗🏘🏙🏚🏛🏜🏝🏞🏟🏳🏵🏷🐿👁📽🕉🕊🕯🕰🕳🕴🕵🕶🕷🕸🕹🖇🖊🖋🖌🖍🖐🖥🖨🖱🖲🖼🗂🗃🗄🗑🗒🗓🗜🗝🗞🗡🗣🗨🗯🗳🗺🛋🛍🛎🛏🛠🛡🛢🛣🛤🛥🛩🛰🛳"

# width_of <text>: how many columns the text takes in a terminal. An emoji
# (U+1F000 and up, or one of _WIDE) takes two; a character a variation
# selector draws as an emoji (⏲️ ⚙️ 🕹️) takes one, as some terminals draw it
# one column wide and others two: emoji pads it to two either way. A
# zero-width joiner takes none, anything else one.
width_of() {
  local text=$1 i c code n=0 last=0
  for ((i = 0; i < ${#text}; i++)); do
    c=${text:i:1}
    printf -v code '%d' "'$c"
    if [ "$code" -eq 65039 ]; then
      # After one of _TEXT, the selector marks a text character: one
      # column, like the others.
      if [ "$last" -eq 2 ]; then n=$((n - 1)); fi
      last=0
    elif [ "$code" -eq 8205 ]; then
      last=0
    elif [ "$code" -ge 126976 ]; then
      n=$((n + 2)) last=3
      if [[ $_TEXT == *"$c"* ]]; then last=2; fi
    elif [ "$code" -ge 8986 ] && [[ $_WIDE == *"$c"* ]]; then
      # From U+231A (⌚) only: below it, and in a C locale where c is one
      # byte, nothing is one of _WIDE.
      n=$((n + 2)) last=3
    else
      n=$((n + 1)) last=1
    fi
  done
  printf '%s' "$n"
}

# emoji "⏲️": the emoji, two columns wide in every terminal. One drawn with a
# variation selector, or any other text character, gets a space after it, so
# the text after it lines up whichever width the terminal draws it.
emoji() {
  if [ "$(width_of "$1")" -ge 2 ]; then printf '%s' "$1"; else printf '%s ' "$1"; fi
}

# tool_start <tool>: a line opening the tool's own output, after a blank
# line, as `── <tool> ───…`; tool_end: the line closing it. Both are as wide
# as rule_width, so the two frame what the tool printed. They fit a narrower
# terminal, so they don't wrap: its width from BOX_COLS (run-action.sh sets
# it, as a step's output is piped), else from tput when the output is the
# terminal. Never from /dev/tty: a background process that touches the
# terminal is stopped. In CI they stay 72.
rule_width=72
_box_cols=${BOX_COLS:-}
if [ -z "$_box_cols" ] && [ -t 1 ]; then _box_cols=$(tput cols 2>/dev/null || true); fi
# A whole number of up to four digits, read in base 10 (08 is no octal).
case "$_box_cols" in
  '' | *[!0-9]* | ?????*) _box_cols="" ;;
  *)
    _box_cols=$((10#$_box_cols))
    if [ "$((_box_cols - 2))" -lt "$rule_width" ]; then rule_width=$((_box_cols - 2)); fi
    if [ "$rule_width" -lt 20 ]; then rule_width=20; fi
    ;;
esac
tool_start() {
  local text="── $1 " rule width pad
  _LIST_ENDED=0
  width=$(width_of "$text")
  # A title wider than the line gets no rule after it, rather than a wider one.
  pad=$((rule_width - width))
  if [ "$pad" -lt 0 ]; then pad=0; fi
  printf -v rule '%*s' "$pad" ''
  printf '\n%s%s\n' "$text" "${rule// /─}"
}
tool_end() {
  local rule
  _LIST_ENDED=0
  printf -v rule '%*s' "$rule_width" ''
  printf '%s\n' "${rule// /─}"
}

# A walkthrough's lines stop at 40 columns, not the 72 of an action's log: a
# line already printed can't follow a terminal made narrower, so one that
# never reaches its edge never wraps.
if [ "$rule_width" -gt 40 ]; then rule_width=40; fi

# ── questions ─────────────────────────────────────────────────────────────
# Every question a walkthrough asks, in one look: a ? in bold 8bit purple. A
# script that is not a walkthrough may copy this section alone, from here to
# the end marker; it needs BOLD, DIM, RESET, GREEN, note, error and
# width_of.
#
# With --yes (YES=1) nothing waits: each question shows what it took.
#   confirm  no          want         yes
#   ask      the current value, or fails without one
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
  local line value sq="'\\''"; line=$(grep -E "^${1}=" "$ENV_FILE" | tail -n1) || return 1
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

# ask_secret KEY "question": as ask, but nothing shows as it is typed.
ask_secret() {
  local key="$1" prompt="$2" current input rc=0
  _LIST_ENDED=0
  current=$(_existing "$key" || true)
  if (( YES )); then
    if [[ -z "$current" ]]; then error "${prompt%:}: none saved yet; run it without --yes"; return 1; fi
    _took "$prompt" "kept"; printf -v "$key" '%s' "$current"; return 0
  fi
  printf '  %s? %s%s ' "$QUESTION" "$prompt" "$RESET"
  [[ -n "$current" ]] && printf '%s[Enter keeps current]%s ' "$DIM" "$RESET"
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

# A list hides the cursor and turns off line wrap: both come back however
# the script ends.
# A script that sets an EXIT trap of its own calls _restore from it.
_restore() { if [[ -t 1 ]]; then printf '\e[?25h\e[?7h'; fi; }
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
  # --yes draws the list once, as it starts, and takes it: Enter.
  if (( YES )); then key=""; else key=x; fi
  local drawn=0
  while :; do
    # Off a terminal the list is drawn once, and the pick shown at the end:
    # a redraw moves the cursor up, which a log can't.
    if (( drawn )) && [[ ! -t 1 ]]; then :; else
    for ((i = 0; i < n; i++)); do
      desc=${descs[i]}
      # Cut by the columns it takes, not its characters: an emoji is two.
      if (( $(width_of "$desc") > room )); then
        while [[ -n "$desc" ]] && (( $(width_of "$desc") > room - 1 )); do desc=${desc%?}; done
        if (( room > 1 )); then desc="$desc…"; else desc=""; fi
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
      IFS= read -rsn2 -t 0.05 rest || rest=""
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
        [[ -t 1 ]] && printf '\e[?25h\e[?7h'
        printf '\n'
        note "cancelled"
        return 1
        ;;
      '') break ;;
    esac
    if [[ -t 1 ]]; then printf '\e[%dA' "$n"; fi
  done
  if [[ -t 1 ]]; then printf '\e[?25h\e[?7h'
  elif (( ! YES )); then printf '  %s❯%s %s\n' "$QUESTION" "$RESET" "${labels[cur]}"; fi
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
  grep -vE "^${key}=" "$ENV_FILE" > "$tmp" || true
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
    if [[ "${s#*|}" == "$1" ]]; then emoji "${s%%|*}"; return; fi
  done
  emoji '•'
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
  box "👾 8bit industries" "$(emoji "$EMOJI") $NAME" "${#STAGES[@]} stages · one screen each" "Ctrl-C stops it; safe to run again"
  heading "🧭 Contents"
  printf '\n'
  for ((i = 0; i < ${#STAGES[@]}; i++)); do
    s=${STAGES[i]}
    printf '  %2d. %s %s\n' $((i + 1)) "$(emoji "${s%%|*}")" "${s#*|}"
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
  box "👾 8bit industries" "$(emoji "$EMOJI") $NAME" "$(emoji_of "$1") $1 · stage $_STAGE_INDEX/${#STAGES[@]}"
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
  local sec item s what where width colour w
  for sec in "${SUMMARY_SECTIONS[@]}"; do
    # The widest WHAT in columns, as width_of counts them: printf pads by
    # bytes, so an emoji or an é would push its arrow out of line.
    width=0
    for item in "${SUMMARY_ITEMS[@]}"; do
      IFS=$'\t' read -r s what where <<<"$item"
      [[ "$s" == "$sec" ]] || continue
      w=$(width_of "$what")
      if (( w > width )); then width=$w; fi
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
      # Coloured, then padded to the widest, so the arrows line up.
      w=$(width_of "$what")
      printf '  %s%s%s%*s  %s→%s %s\n' "$colour" "$what" "${colour:+$RESET}" "$((width - w))" "" "$DIM" "$RESET" "$(links "$where")"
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
  box "👾 8bit industries" "$(emoji "$EMOJI") $NAME" "$result"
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
# Requests a gitleaks-action licence key for the organisation, then stores
# it as the organisation secret GITLEAKS_LICENSE, which every pipeline
# passes to the secret scan.

NAME="GITLEAKS LICENCE"
EMOJI="🤫"
SCRIPT="gitleaks-license.sh"
STAGES=(
  "📝|Request the key"
  "🔑|Enter the key"
  "🏢|Store it for the organisation"
)
USAGE_ARGS="[--org=NAME] [--replace]"
USAGE="  --org=NAME   The organisation to store the key for. Without it, the owner
               of the repository this runs in, as gh sees it.
  --replace    Replace the organisation secret when it exists, without asking.

  With --yes, the key comes from the exported GITLEAKS_LICENSE."
ENV_FILE="/dev/null" # the key never touches the disk

GL_ORG=""           # --org, or the owner of the repository this runs in
GL_SECRET="GITLEAKS_LICENSE"
GL_FORM="https://forms.gle/8e8xPF72nS3TiY7G9"
GL_REPLACE=0         # --replace: an existing secret is replaced without asking
GL_GIVEN=${GITLEAKS_LICENSE:-} # the key, when it was exported before the run
GL_FAILED=0          # 1 when the secret could not be stored: the exit status

# own_flag FLAG: --org=NAME and --replace, the flags of this walkthrough.
own_flag() {
  case $1 in
    --replace) GL_REPLACE=1 ;;
    --org=?*) GL_ORG=${1#--org=} ;;
    *) return 1 ;;
  esac
}

# find_org: GL_ORG from --org, else the owner of the repository this runs
# in, else asked. Fails with --yes when there is none.
find_org() {
  if [[ -z $GL_ORG ]] && command -v gh > /dev/null 2>&1; then
    GL_ORG=$(gh repo view --json owner --jq .owner.login 2> /dev/null || true)
  fi
  if [[ -z $GL_ORG ]] && (( ! YES )); then
    ask GL_ORG "Organisation:" || true
  fi
  if [[ -z $GL_ORG ]]; then
    error "no organisation: run it with --org=NAME, in a clone of one of its repositories"
    exit 1
  fi
}

# gh_org_admin: gh is logged in with a token that may set the
# organisation's secrets: admin:org, or, for a token that lists no scopes
# (GH_TOKEN, a fine-grained token), the right to list them.
gh_org_admin() {
  command -v gh > /dev/null 2>&1 || return 1
  local status
  status=$(gh auth status 2>&1) || return 1
  if [[ $status == *"'admin:org'"* ]]; then return 0; fi
  gh secret list --org "$GL_ORG" > /dev/null 2>&1
}

# gh_org_secret_exists: the organisation has the secret already.
gh_org_secret_exists() {
  grep -qxF "$GL_SECRET" < <(gh secret list --org "$GL_ORG" --json name --jq '.[].name' 2> /dev/null)
}

# set_org_secret VALUE: the organisation secret, readable by all its
# repositories, the value on gh's stdin, never on its command line. gh's own
# error stays on screen.
set_org_secret() {
  if printf '%s' "$1" | gh secret set "$GL_SECRET" --org "$GL_ORG" --visibility all > /dev/null; then
    WRITTEN_SECRET+=("$GL_SECRET")
    done_ "set" "organisation secret $GL_SECRET"
    return 0
  fi
  error "gh could not set $GL_SECRET: run it again"
  return 1
}

request_key() {
  stage "Request the key"
  plan "gitleaks-action needs a licence key in a repository of an organisation." \
    "The key is free: a form asks for a name, an email and a company, and mails it."
  if (( YES )) || [[ -n $GL_GIVEN ]]; then
    note "form skipped: the key is given"
  elif ! want "Request a licence key now?"; then
    note "form skipped: the key was requested before"
  else
    open_url "$GL_FORM"
    step "Fill in your name, your email and your company."
    step "Submit it; the key arrives by email shortly after."
    printf '\n'
    if ! want "Submitted the form?"; then
      SKIPPED+=("licence key: request it at $GL_FORM, then run this again")
      done_stage
      finish "Run .github/actions/scan-secrets/$SCRIPT again once the key is in your inbox."
      exit 0
    fi
    record "form" "submitted"
  fi
  done_stage
}

enter_key() {
  stage "Enter the key"
  plan "Paste the key from the email; nothing shows as you type." \
    "Keep it in your password manager: a run that stops asks for it again."
  GITLEAKS_LICENSE=$GL_GIVEN
  if [[ -z $GITLEAKS_LICENSE ]] && (( ! YES )); then
    ask_secret GITLEAKS_LICENSE "Licence key:" || true
  fi
  # Spaces copied around the key from the email are not part of it.
  GITLEAKS_LICENSE=${GITLEAKS_LICENSE//[[:space:]]/}
  if [[ -z $GITLEAKS_LICENSE ]]; then
    error "no licence key: run it again with the key at hand"
    SKIPPED+=("licence key: export $GL_SECRET, or run it again without --yes")
    done_stage
    finish
    exit 1
  fi
  record "licence key" "held in memory for this run"
  done_stage
}

store_key() {
  local exists=0 store=0 mark="+"
  stage "Store it for the organisation"
  plan "Stores the key as the organisation secret $GL_SECRET." \
    "Every repository of $GL_ORG may read it."
  if ! gh_org_admin; then
    error "gh may not set organisation secrets: gh auth refresh -h github.com -s admin:org"
    SKIPPED+=("organisation secret $GL_SECRET: gh auth refresh -h github.com -s admin:org, then run this again")
    GL_FAILED=1
    done_stage
    return
  fi
  if gh_org_secret_exists; then exists=1 mark="~"; fi
  tool_start "$GL_ORG secrets"
  if (( exists )); then
    printf '%s\n' "~ $GL_SECRET: replaced, readable by all repositories" | diff_lines
  else
    printf '%s\n' "+ $GL_SECRET: readable by all repositories" | diff_lines
  fi
  tool_end
  if (( exists && GL_REPLACE )); then
    store=1
    note "replaced: --replace"
  elif (( exists )); then
    if confirm "Replace the organisation secret $GL_SECRET?"; then store=1; fi
  elif want "Store it for all repositories of $GL_ORG?"; then
    store=1
  fi
  if (( store )); then
    if set_org_secret "$GITLEAKS_LICENSE"; then
      record "$mark $GL_SECRET" "organisation $GL_ORG, all repositories"
    else
      SKIPPED+=("organisation secret $GL_SECRET: run this again")
      GL_FAILED=1
    fi
  elif (( exists )); then
    note "kept"
    SKIPPED+=("organisation secret $GL_SECRET: kept; run this again with --replace to replace it")
  else
    note "not stored"
    SKIPPED+=("organisation secret $GL_SECRET: run this again")
  fi
  done_stage
}

main() {
  start "$@"
  find_org
  intro "Requests a free gitleaks-action licence key for $GL_ORG." \
    "Stores it as the organisation secret $GL_SECRET." \
    "The key is held in memory only, never written to disk."
  request_key
  enter_key
  store_key
  finish "Every pipeline passes the secret to the scan by name:" \
    "secrets: { GITLEAKS_LICENSE: \${{ secrets.GITLEAKS_LICENSE }} }"
  exit "$GL_FAILED"
}

main "$@"
