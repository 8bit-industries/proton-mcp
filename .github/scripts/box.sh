# shellcheck shell=bash
# Copy of the 8bit-industries shared script box.sh; change the source and copy it again.
# The 8bit industries heading of an action's log, and its result box.
# Sourced by each action's Prepare step, which draws the heading, by
# report.sh, which draws the result box, and by the detect-changes and
# security-gate actions, which draw both.
#
# box, _WIDE, _TEXT, width_of, emoji, tool_start and tool_end are copied
# into the 8bit walkthrough library, src/skills/walkthrough/base.sh of the
# organisation's skills: a change to them here is copied there too.
#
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
  width=$(width_of "$text")
  # A title wider than the line gets no rule after it, rather than a wider one.
  pad=$((rule_width - width))
  if [ "$pad" -lt 0 ]; then pad=0; fi
  printf -v rule '%*s' "$pad" ''
  printf '\n%s%s\n' "$text" "${rule// /─}"
}
tool_end() {
  local rule
  printf -v rule '%*s' "$rule_width" ''
  printf '%s\n' "${rule// /─}"
}

# inputs <name> <value> [<name> <value> ...]: what a scan or lint was called
# with, under a `parameters:` heading, one per line: every input of its
# action.yml. A value of several lines (a list of paths) continues under its
# first line. Never pass a secret: name whose it is instead.
inputs() {
  printf '  parameters:\n'
  pairs "$@"
}

# info <name> <value> [<name> <value> ...]: what the run found or derived
# rather than was given (an event, a branch, a config file), after a blank
# line under an `info:` heading. Never pass a secret.
info() {
  printf '\n  info:\n'
  pairs "$@"
}

# A value in either list may carry a mark, set beside its first line and
# aligned with the other marks of the list: `(default)`, `(org default)`.
# mark, mark_default and mark_config make such a value.

# mark <value> <mark>: the value, carrying the mark.
mark() { printf '%s\x1f%s' "$1" "$2"; }

# mark_default <value> <default>: the value, marked `(default)` when it is
# the default. A caller that passes the default itself is marked too: an
# action cannot tell who chose a value.
mark_default() {
  if [ "$1" = "$2" ]; then mark "$1" "(default)"; else printf '%s' "$1"; fi
}

# mark_config <file>: the configuration a scan or lint reads, as
# .github/configs/<file>, marked `(repository's own)` when the checkout has
# that file and `(org default)` when it has not. The same test by which the
# scan or lint step picks the file, so the heading and the step agree.
#
# In a Copy the default itself is in the checkout, put there by
# copy-job-templates.sh under the header it also knows its copies by: a file
# that opens with that header is the org default still.
mark_config() {
  if own_config "$1"; then
    mark ".github/configs/$1" "(repository's own)"
  else
    mark ".github/configs/$1" "(org default)"
  fi
}

# own_config <file>: whether the checkout has its own .github/configs/<file>,
# not the org default copied there. The test behind mark_config, which a
# Prepare step that chooses the file for its lint also uses, so the heading
# and the lint agree.
own_config() {
  local file=".github/configs/$1"
  [ -f "$file" ] && ! head -n 1 "$file" | grep -qF '# Copy of the 8bit-industries default configuration'
}

# pairs <name> <value> ...: the names aligned, each value beside its name,
# and the marks aligned after the longest first line that carries one.
# Names and values are measured in columns, as width_of counts them:
# `! skipped` is nine, `👾 x` four. An emoji drawn with a variation selector
# (⚙️) counts as one, as width_of counts it, and nothing pads it here: its
# mark sits a column out where a terminal draws it two wide.
pairs() {
  local separator=$'\x1f' width=0 wide=0 i name value note line lead first len pad gap
  for ((i = 1; i < $#; i += 2)); do
    name=${!i}
    len=$(width_of "$name")
    if [ "$len" -gt "$width" ]; then width=$len; fi
    value=$((i + 1))
    value=${!value}
    case "$value" in
      *"$separator"*)
        first=${value%"$separator"*}
        first=${first%%$'\n'*}
        len=$(width_of "$first")
        if [ "$len" -gt "$wide" ]; then wide=$len; fi
        ;;
    esac
  done
  while [ "$#" -ge 2 ]; do
    name=$1 value=$2 note=""
    shift 2
    case "$value" in
      *"$separator"*) note=${value##*"$separator"} value=${value%"$separator"*} ;;
    esac
    lead=$name
    # Padded by hand, here and below: printf's width counts bytes.
    gap=$((width - $(width_of "$lead")))
    while IFS= read -r line; do
      if [ -n "$note" ]; then
        len=$(width_of "$line")
        pad=$((wide - len))
        printf '    %s%*s  %s%*s  %s\n' "$lead" "$gap" '' "$line" "$pad" '' "$note"
        note=""
      else
        printf '    %s%*s  %s\n' "$lead" "$gap" '' "$line"
      fi
      lead="" gap=$width
    done <<< "$value"
  done
}

# summary_block <title> <file>: the file's text as markdown for a job
# summary, folded under its title in a code block, so a long plan or log
# stays one line until opened. Printed to stdout: an action's step writes it
# to the file its Report step appends to the summary.
summary_block() {
  local title=$1 file=$2
  printf '<details><summary>%s</summary>\n\n```\n' "$title"
  cat "$file"
  printf '```\n\n</details>\n'
}
