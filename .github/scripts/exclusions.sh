# shellcheck shell=bash
# Copy of the 8bit-industries shared script exclusions.sh; change the source and copy it again.
# The files a scan or lint leaves out. Sourced, after box.sh, by the Prepare
# step of every scan-* and lint-* action that reads files, which splits the
# files with `exclusions`, and by the steps after it that hand the split to
# their tool with `cover`.
#
# A check leaves out what two lists of git globs match, added together:
# default.ignore beside its action.yml, which travels with the action into a
# Copy, and the repository's own .github/configs/<check>.ignore, when it has
# one. One glob per line; surrounding whitespace, blank lines and lines
# starting with # are skipped. A glob is git's own, as `:(glob)` pathspec
# magic reads it: `*` and `?` stay inside a directory, `**` crosses
# directories, `**/` in front matches at any depth, the root included, and a
# glob without a wildcard matches that file, or that directory and
# everything under it. Only tracked files count: git lists them, so the
# Pipeline and a machine split the same files.
#
# exclusions <default.ignore> <own .ignore> <prefix> <path>...: the tracked
# files under the paths, split in two and NUL-separated: <prefix>.included,
# what the check reads, and <prefix>.excluded, what the globs leave out. Every
# glob, NUL-separated and in file order, goes to <prefix>.globs. What git does
# not track under the paths, untracked and ignored alike, goes to
# <prefix>.untracked, a directory that holds nothing tracked as one entry
# ending in a slash: a pipeline's checkout has none of it, so a tool that is
# handed whole directories must leave it out too, or a machine would check
# files the Pipeline never sees. For Prepare's
# heading it sets
#   excluded_count   how many files are left out
#   exclusions_info  the pairs `info` takes: the repository's .ignore when it
#                    has one, `(added to the org default)`, and the
#                    `! skipped` line when anything is left out, which names
#                    each glob that matched a file, in file order
# and returns 1, after an ::error that names the file and the glob, when git
# cannot read a glob.
#
# cover <set> <other> <path>...: the fewest files and directories, at or under
# the paths, that hold every file of the NUL-separated list <set> and none of
# <other>, NUL-separated on stdout in the order of <set>. A directory ends in
# a slash, the root is `./`. How a tool that takes directories is told what
# to read, or what to leave out, exactly as git split the files.

# ignore_lines: stdin, one entry per line, trimmed, without blank lines and
# comments (#), NUL-separated on stdout.
ignore_lines() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in "" | "#"*) continue ;; esac
    printf '%s\0' "$line"
  done
}

# nul_count <file>: how many NUL-separated entries the file holds.
nul_count() { tr -cd '\0' < "$1" | wc -c; }

exclusions() {
  local default_ignore=$1 own_ignore=$2 prefix=$3
  shift 3
  local glob file i total rest list
  local -a globs=() sources=() matched=()
  local -A seen=()

  # The globs: the default's, then the repository's, each checked once.
  for file in "$default_ignore" "$own_ignore"; do
    [ -f "$file" ] || continue
    while IFS= read -r -d '' glob; do
      globs+=("$glob")
      sources+=("$file")
    done < <(ignore_lines < "$file")
  done
  : > "$prefix.globs"
  for i in "${!globs[@]}"; do
    if ! git ls-files -- ":(glob)${globs[i]}" > /dev/null 2>&1; then
      echo "::error file=${sources[i]}::not a git glob relative to the repository: '${globs[i]}'"
      return 1
    fi
    printf '%s\0' "${globs[i]}" >> "$prefix.globs"
  done

  # The split. git lists both in the same order, byte by byte, so comm can
  # take one from the other.
  git ls-files -z -- "$@" "${globs[@]/#/:(exclude,glob)}" > "$prefix.included"
  git ls-files -z -- "$@" | LC_ALL=C comm -z -23 - "$prefix.included" > "$prefix.excluded"
  excluded_count=$(nul_count "$prefix.excluded")
  git ls-files -z --others --directory --no-empty-directory -- "$@" > "$prefix.untracked"

  # The globs that left out a file, each once: those that leave fewer files
  # than there are.
  if [ "$excluded_count" -gt 0 ]; then
    total=$(git ls-files -z -- "$@" | tr -cd '\0' | wc -c)
    for glob in "${globs[@]}"; do
      [ -z "${seen[$glob]-}" ] || continue
      seen[$glob]=1
      rest=$(git ls-files -z -- "$@" ":(exclude,glob)$glob" | tr -cd '\0' | wc -c)
      if [ "$rest" -lt "$total" ]; then matched+=("$glob"); fi
    done
  fi

  # The heading's pairs.
  exclusions_info=()
  if [ -f "$own_ignore" ]; then
    exclusions_info+=(exclusions "$(mark "$own_ignore" "(added to the org default)")")
  fi
  if [ "$excluded_count" -gt 0 ]; then
    printf -v list '%s, ' "${matched[@]}"
    if [ "$excluded_count" -eq 1 ]; then rest="1 file"; else rest="${excluded_count} files"; fi
    exclusions_info+=("! skipped" "${rest}: ${list%, }")
  fi
}

cover() {
  local set=$1 other=$2 path file dir rest part ancestor root pick within
  shift 2
  local -a roots=() ancestors=()
  # Keyed with a slash in front, as a key cannot be empty: / is the root.
  local -A tainted=() emitted=()

  # The paths as git names them: no ./ in front, no slash behind, the root
  # empty.
  for path in "$@"; do
    path=${path#./}
    path=${path%/}
    if [ "$path" = . ]; then path=""; fi
    roots+=("$path")
  done

  # Every directory that holds a file of <other> cannot be given whole.
  while IFS= read -r -d '' file; do
    tainted[/]=1
    dir=$file
    while [[ $dir == */* ]]; do
      dir=${dir%/*}
      tainted[/$dir]=1
    done
  done < "$other"

  # Each file of <set>, as its highest directory that may be given whole and
  # is at or under a path; as itself when there is none.
  while IFS= read -r -d '' file; do
    ancestors=("")
    rest=$file
    part=""
    while [[ $rest == */* ]]; do
      part=${part:+$part/}${rest%%/*}
      rest=${rest#*/}
      ancestors+=("$part")
    done
    pick=$file
    for ancestor in "${ancestors[@]}"; do
      [ -z "${tainted[/$ancestor]-}" ] || continue
      within=false
      for root in "${roots[@]}"; do
        if [ -z "$root" ] || [ "$ancestor" = "$root" ] || [[ $ancestor == "$root"/* ]]; then
          within=true
          break
        fi
      done
      if [ "$within" = true ]; then
        pick=${ancestor:-.}/
        break
      fi
    done
    if [ -z "${emitted[/$pick]-}" ]; then
      emitted[/$pick]=1
      printf '%s\0' "$pick"
    fi
  done < "$set"
}
