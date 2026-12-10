# lint-agents: the template match of lint.sh, in POSIX awk (mawk on a
# machine, gawk on a runner).
#
#   awk -v template=<file> -v repository=<name> -f template.awk AGENTS.md
#
# Holds AGENTS.md to the template and prints each finding as one line,
# `<line>\t<rule>\t<message>`; prints nothing when it matches.
#
# The template is markdown. Before its first line may come, in order: the
# three-line header a Copy puts on a copied configuration, a front matter
# between two `---` lines, which is skipped, and HTML
# comments, which are skipped wherever they stand on lines of their own.
#
# Both files are cut into sections at every `#`, `##` and `###` heading
# outside a code fence; the text before the first heading is a section too.
#
#   - The file's headings are the template's, in order and at the same level.
#     A template heading that ends in ` {{optional}}` may be left out.
#   - A section whose template text is one `{{…}}` alone takes any text,
#     deeper headings included: `## Rules` with `{{rules}}` may hold any
#     `###`.
#   - Otherwise the section's text is the template's: `{{name}}` stands for
#     any text, none included, `{{repository}}` for the repository's name
#     when it is known, and every run of whitespace counts as one space.
#
# The rules: AGENTS003 a heading, AGENTS004 a section's text.

# ── helpers ─────────────────────────────────────────────────────────────────

# trim <s>: without its leading and trailing whitespace.
function trim(s) {
  sub(/^[ \t\r\n]+/, "", s)
  sub(/[ \t\r\n]+$/, "", s)
  return s
}

# flat <s>: every run of whitespace one space, trimmed.
function flat(s) {
  gsub(/[ \t\r\n]+/, " ", s)
  return trim(s)
}

# short <s>: at most 70 characters, for a message.
function short(s) {
  return length(s) > 70 ? substr(s, 1, 70) "…" : s
}

# finding <line> <rule> <message>
function finding(line, rule, message) {
  printf "%d\t%s\t%s\n", line, rule, message
  findings++
}

# heading_level <line>: 1 to 3 for a `#` to `###` heading, otherwise 0.
function heading_level(line) {
  if (line ~ /^# /) return 1
  if (line ~ /^## /) return 2
  if (line ~ /^### /) return 3
  return 0
}

# cut <prefix> <count> <lines> <numbers>: the lines, cut into sections, as
# the arrays <prefix>_level, _title, _line, _text, indexed from 0 (the text
# before the first heading, level 0). Sets cut_count.
function cut(kind, count, lines, numbers,    i, n, fence, level, line, run) {
  n = 0
  if (kind == "t") { t_level[0] = 0; t_title[0] = ""; t_line[0] = 1; t_text[0] = "" }
  else { f_level[0] = 0; f_title[0] = ""; f_line[0] = 1; f_text[0] = "" }
  fence = ""
  for (i = 1; i <= count; i++) {
    line = lines[i]
    # A fence opens with three or more ` or ~ and closes only on a run of
    # the same character at least as long, with nothing after it.
    if (match(line, /^[ ]*(```+|~~~+)/)) {
      run = substr(line, RSTART, RLENGTH)
      sub(/^[ ]*/, "", run)
      if (fence == "") fence = run
      else if (substr(run, 1, 1) == substr(fence, 1, 1) && length(run) >= length(fence) && trim(substr(line, RSTART + RLENGTH)) == "") fence = ""
    }
    level = fence != "" ? 0 : heading_level(line)
    if (level > 0) {
      n++
      if (kind == "t") { t_level[n] = level; t_title[n] = trim(substr(line, level + 2)); t_line[n] = numbers[i]; t_text[n] = "" }
      else { f_level[n] = level; f_title[n] = trim(substr(line, level + 2)); f_line[n] = numbers[i]; f_text[n] = "" }
    } else if (kind == "t") {
      t_text[n] = t_text[n] line "\n"
    } else {
      f_text[n] = f_text[n] line "\n"
    }
  }
  cut_count = n
}

# same <wanted> <text> <line> <title>: whether the text is the template's
# wanted text, `{{…}}` standing for any text. A mismatch is a finding at the
# line that says where they part.
function same(wanted, text, line, title,    lits, n, w, name, k, pos, at, rest, i, expected, found) {
  wanted = flat(wanted)
  text = flat(text)
  # The literal pieces between the wildcards, lits[0..n]; a known
  # {{repository}} is literal.
  n = 0
  lits[0] = ""
  w = wanted
  while (match(w, /\{\{[^}]*\}\}/)) {
    lits[n] = lits[n] substr(w, 1, RSTART - 1)
    name = trim(substr(w, RSTART + 2, RLENGTH - 4))
    w = substr(w, RSTART + RLENGTH)
    if (name == "repository" && repository != "") {
      lits[n] = lits[n] repository
    } else {
      n++
      lits[n] = ""
    }
  }
  lits[n] = lits[n] w
  # The first piece starts the text, the last ends it, and those between
  # follow in order: the first place each fits leaves the most room for the
  # rest.
  if (n == 0) {
    if (text == lits[0]) return 1
    return parted(lits[0], text, line, title)
  }
  if (substr(text, 1, length(lits[0])) != lits[0]) return parted(lits[0], text, line, title)
  pos = length(lits[0]) + 1
  for (k = 1; k < n; k++) {
    if (lits[k] == "") continue
    at = index(substr(text, pos), lits[k])
    if (at == 0) {
      finding(line, "AGENTS004", sprintf("%s: expected \"%s\" after \"%s\"", title, short(lits[k]), short(substr(text, pos > 40 ? pos - 40 : 1, 40))))
      return 0
    }
    pos += at - 1 + length(lits[k])
  }
  rest = substr(text, pos)
  if (lits[n] == "") return 1
  if (length(rest) >= length(lits[n]) && substr(rest, length(rest) - length(lits[n]) + 1) == lits[n]) return 1
  # The whole end is there, with more after it.
  at = index(rest, lits[n])
  if (at > 0) {
    i = at + length(lits[n])
    finding(line, "AGENTS004", sprintf("%s: expected nothing after \"%s\", found \"%s\"", title, short(substr(lits[n], length(lits[n]) > 40 ? length(lits[n]) - 39 : 1)), short(trim(substr(rest, i)))))
    return 0
  }
  finding(line, "AGENTS004", sprintf("%s: expected it to end with \"%s\", found \"%s\"", title, short(lits[n]), short(substr(rest, length(rest) > 70 ? length(rest) - 69 : 1))))
  return 0
}

# parted <expected> <text> <line> <title>: a finding where the text first
# differs from the start the template expects.
function parted(expected, text, line, title,    i) {
  i = 1
  while (i <= length(expected) && substr(expected, i, 1) == substr(text, i, 1)) i++
  # From the start of the word they part in, which reads better.
  while (i > 1 && i <= length(expected) && substr(expected, i - 1, 1) != " ") i--
  if (i > length(expected)) {
    finding(line, "AGENTS004", sprintf("%s: expected nothing after \"%s\", found \"%s\"", title, short(substr(expected, i > 40 ? i - 40 : 1)), short(substr(text, i))))
  } else if (text == "") {
    finding(line, "AGENTS004", sprintf("%s: expected \"%s\", found nothing", title, short(expected)))
  } else {
    finding(line, "AGENTS004", sprintf("%s: expected \"%s\", found \"%s\"", title, short(substr(expected, i)), short(substr(text, i))))
  }
  return 0
}

# heading <level> <title>: as written, `## Rules`.
function heading(level, title) {
  return substr("###", 1, level) " " title
}

# ── the template ────────────────────────────────────────────────────────────
# Read whole before the file: its header, front matter and comments left out.

BEGIN {
  count = 0
  state = "start"
  number = 0
  while ((getline raw < template) > 0) {
    number++
    sub(/\r$/, "", raw)
    if (number == 1 && raw ~ /^# Copy of the 8bit-industries default configuration/) { skip = 2; continue }
    if (skip > 0 && raw ~ /^#/) { skip--; continue }
    skip = 0
    if (state == "start" && raw == "---") { state = "front"; continue }
    if (state == "front") {
      if (raw == "---") { state = "body"; continue }
      continue
    }
    if (state == "comment") { if (raw ~ /-->[ \t]*$/) state = "body"; continue }
    if (raw ~ /^[ \t]*<!--/) { if (raw !~ /-->[ \t]*$/) state = "comment"; else state = "body"; continue }
    if (state == "start" && trim(raw) == "") continue
    state = "body"
    count++
    tlines[count] = raw
    tnumbers[count] = number
  }
  close(template)
  if (number == 0) {
    print "the template " template " is empty or missing" > "/dev/stderr"
    exit 2
  }
  cut("t", count, tlines, tnumbers)
  t_count = cut_count
  for (i = 0; i <= t_count; i++) {
    t_optional[i] = 0
    if (t_title[i] ~ / \{\{optional\}\}$/) { t_optional[i] = 1; sub(/ \{\{optional\}\}$/, "", t_title[i]) }
    t_free[i] = (trim(t_text[i]) ~ /^\{\{[^}]*\}\}$/)
  }
}

# ── the file ────────────────────────────────────────────────────────────────

{ flines[FNR] = $0; fnumbers[FNR] = FNR; last = FNR }

END {
  if (number == 0) exit 2
  cut("f", last, flines, fnumbers)
  f_count = cut_count

  # The text before the first heading, then each template section in turn.
  f = 1
  same(t_text[0], f_text[0], 1, "before the first heading") || 0
  for (t = 1; t <= t_count; t++) {
    if (f <= f_count && f_level[f] == t_level[t] && f_title[f] == t_title[t]) {
      text = f_text[f]
      start = f_line[f]
      f++
      # A free section takes the deeper headings that follow it.
      if (t_free[t]) {
        while (f <= f_count && f_level[f] > t_level[t]) { text = text heading(f_level[f], f_title[f]) "\n" f_text[f]; f++ }
      }
      if (!t_free[t]) same(t_text[t], text, start, heading(t_level[t], t_title[t]))
      continue
    }
    if (t_optional[t]) continue
    if (f <= f_count) {
      finding(f_line[f], "AGENTS003", sprintf("expected \"%s\", found \"%s\"", heading(t_level[t], t_title[t]), heading(f_level[f], f_title[f])))
    } else {
      finding(last > 0 ? last : 1, "AGENTS003", sprintf("expected \"%s\" after the last section", heading(t_level[t], t_title[t])))
    }
    # The headings no longer line up: what follows would only repeat it.
    f = f_count + 1
    break
  }
  if (t > t_count) {
    for (; f <= f_count; f++) finding(f_line[f], "AGENTS003", sprintf("\"%s\" is not in the template", heading(f_level[f], f_title[f])))
  }
}
