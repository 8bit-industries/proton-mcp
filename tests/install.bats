#!/usr/bin/env bats
# install.sh: the download of a release, from `curl | bash`. fetch puts a
# release in a folder: the latest or PROTON_MCP_VERSION's, checked against
# its sha256, swapped in whole, with the installation's own files carried
# over. curl is a stub that serves fixture releases from a folder; tar,
# sha256sum and git are real. install.sh is sourced, so it only defines.

setup() {
  # git as on a runner: a git hook hands its commands the repository it runs
  # for (GIT_DIR, GIT_INDEX_FILE and the rest), which would override the
  # fixtures' own.
  mapfile -t git_local < <(git rev-parse --local-env-vars)
  unset "${git_local[@]}" git_local
  # The fixture releases, as GitHub serves them under releases/download/.
  SRV="$BATS_TEST_TMPDIR/srv"
  release v0.1.0 old.txt
  release v0.2.0 new.txt
  LATEST=v0.2.0
  DIR="$BATS_TEST_TMPDIR/home/proton-mcp"
  export SRV DIR LATEST

  # curl: -I answers releases/latest with the latest tag's URL; -o saves the
  # asset the URL names, or fails as curl -f does on a 404.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/curl" << 'STUB'
#!/usr/bin/env bash
out="" head=0
while [ "$#" -gt 1 ]; do
  case $1 in -o) out=$2; shift ;; -*I*) head=1 ;; esac
  shift
done
url=$1
if (( head )); then
  printf 'https://github.com/8bit-industries/proton-mcp/releases/tag/%s' "$LATEST"
  exit 0
fi
file="$SRV/${url#*/releases/download/}"
[ -f "$file" ] || { echo "curl: (22) The requested URL returned error: 404" >&2; exit 22; }
cp "$file" "$out"
STUB
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  # No git of the machine's: no hooks, signing or aliases in the fixtures.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
}

# release <tag> <file>: a release as package.sh makes one: src/compose.yaml,
# src/mcp, the file, VERSION and FILES under proton-mcp/, its sha256 beside.
release() {
  local tag=$1 stage="$BATS_TEST_TMPDIR/stage-$1"
  mkdir -p "$stage/proton-mcp/src/mcp" "$SRV/$tag"
  printf 'services: {}\n' > "$stage/proton-mcp/src/compose.yaml"
  printf '%s\n' "$tag" > "$stage/proton-mcp/src/mcp/server.py"
  printf '%s\n' "$tag" > "$stage/proton-mcp/$2"
  printf '%s\n' "$tag" > "$stage/proton-mcp/VERSION"
  (cd "$stage/proton-mcp" && { find . \( -type f -o -type l \) | sed 's|^\./||'; echo FILES; } | LC_ALL=C sort -u > FILES)
  tar -czf "$SRV/$tag/proton-mcp.tar.gz" -C "$stage" proton-mcp
  (cd "$SRV/$tag" && sha256sum proton-mcp.tar.gz > proton-mcp.tar.gz.sha256)
}

# fetch: runs fetch "$DIR" in a shell of its own, with install.sh sourced.
fetch() {
  run bash -c 'source "$1"; fetch "$2"' _ "$BATS_TEST_DIRNAME/../install.sh" "$DIR"
}

@test "installs the latest release into a new folder" {
  fetch
  [ "$status" -eq 0 ]
  [ "$(cat "$DIR/VERSION")" = v0.2.0 ]
  [ -f "$DIR/new.txt" ]
  [[ "$output" == *"installed"*"v0.2.0"* ]]
}

@test "installs the release PROTON_MCP_VERSION names, with or without v" {
  PROTON_MCP_VERSION=0.1.0 fetch
  [ "$status" -eq 0 ]
  [ "$(cat "$DIR/VERSION")" = v0.1.0 ]
}

@test "leaves a folder that holds the release already as it is" {
  fetch
  touch "$DIR/marker"
  fetch
  [ "$status" -eq 0 ]
  [[ "$output" == *"up to date"* ]]
  [ -f "$DIR/marker" ]
}

@test "an update drops the old release's files and keeps the installation's own" {
  PROTON_MCP_VERSION=v0.1.0 fetch
  printf 'PROTON_MCP_CONFIG=/x\n' > "$DIR/.env"
  printf 'services: {}\n' > "$DIR/compose.override.yaml"
  mkdir -p "$DIR/secrets" && printf 's\n' > "$DIR/secrets/token"
  fetch
  [ "$status" -eq 0 ]
  [ "$(cat "$DIR/VERSION")" = v0.2.0 ]
  [ ! -e "$DIR/old.txt" ]
  [ -f "$DIR/new.txt" ]
  [ "$(cat "$DIR/.env")" = "PROTON_MCP_CONFIG=/x" ]
  [ -f "$DIR/compose.override.yaml" ]
  [ -f "$DIR/secrets/token" ]
  [[ "$output" == *"kept 3 files of your own"* ]]
}

@test "a file of the installation's own that the new release ships stays beside it as .local" {
  PROTON_MCP_VERSION=v0.1.0 fetch
  printf 'mine\n' > "$DIR/new.txt"
  fetch
  [ "$(cat "$DIR/new.txt")" = v0.2.0 ]
  [ "$(cat "$DIR/new.txt.local")" = mine ]
  [[ "$output" == *"new.txt: v0.2.0 ships its own, so yours is new.txt.local now"* ]]
}

@test "a clashing file goes to .local.2 when the person has a .local of their own" {
  PROTON_MCP_VERSION=v0.1.0 fetch
  printf 'mine\n' > "$DIR/new.txt"
  printf 'older\n' > "$DIR/new.txt.local"
  fetch
  [ "$(cat "$DIR/new.txt.local")" = older ]
  [ "$(cat "$DIR/new.txt.local.2")" = mine ]
  [[ "$output" == *"so yours is new.txt.local.2 now"* ]]
}

@test "keeps a file of the installation's own with a space in its name" {
  PROTON_MCP_VERSION=v0.1.0 fetch
  printf 'n\n' > "$DIR/my notes.txt"
  fetch
  [ "$status" -eq 0 ]
  [ "$(cat "$DIR/my notes.txt")" = n ]
}

@test "refuses a download that does not match its checksum, and changes nothing" {
  PROTON_MCP_VERSION=v0.1.0 fetch
  printf '0000  proton-mcp.tar.gz\n' > "$SRV/v0.2.0/proton-mcp.tar.gz.sha256"
  fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"doesn't match its checksum"* ]]
  [ "$(cat "$DIR/VERSION")" = v0.1.0 ]
  [ -z "$(find "$(dirname "$DIR")" -maxdepth 1 -name '*.download.*')" ]
}

@test "fails on a release that does not exist" {
  PROTON_MCP_VERSION=v9.9.9 fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't download v9.9.9"* ]]
  [ ! -e "$DIR" ]
}

@test "replaces a clean git checkout of an earlier install, keeping what git does not track" {
  mkdir -p "$DIR"
  git init -q "$DIR"
  mkdir -p "$DIR/src/mcp"
  printf 'services: {}\n' > "$DIR/src/compose.yaml"
  mkdir -p "$DIR/src/mcp"
  git -C "$DIR" add src/compose.yaml
  git -C "$DIR" -c user.name=t -c user.email=t@example.com commit -q -m first
  printf 'X=1\n' > "$DIR/.env"
  # Pushed: a remote that holds the commit, so nothing is unpushed.
  git clone -q --bare "$DIR" "$BATS_TEST_TMPDIR/remote.git"
  git -C "$DIR" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  git -C "$DIR" fetch -q origin
  fetch
  [ "$status" -eq 0 ]
  [ ! -e "$DIR/.git" ]
  [ "$(cat "$DIR/VERSION")" = v0.2.0 ]
  [ "$(cat "$DIR/.env")" = "X=1" ]
}

@test "refuses a git checkout with uncommitted changes" {
  mkdir -p "$DIR"
  git init -q "$DIR"
  mkdir -p "$DIR/src/mcp"
  printf 'services: {}\n' > "$DIR/src/compose.yaml"
  mkdir -p "$DIR/src/mcp"
  git -C "$DIR" add src/compose.yaml
  fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"a git checkout with uncommitted changes"* ]]
  [ -d "$DIR/.git" ]
}

@test "replaces a clean git checkout from inside a git hook, whose repository is another" {
  mkdir -p "$DIR"
  git init -q "$DIR"
  mkdir -p "$DIR/src/mcp"
  printf 'services: {}\n' > "$DIR/src/compose.yaml"
  mkdir -p "$DIR/src/mcp"
  git -C "$DIR" add src/compose.yaml
  git -C "$DIR" -c user.name=t -c user.email=t@example.com commit -q -m first
  git clone -q --bare "$DIR" "$BATS_TEST_TMPDIR/remote.git"
  git -C "$DIR" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  git -C "$DIR" fetch -q origin
  printf 'X=1\n' > "$DIR/.env"
  # What a hook hands down: another repository, with changes of its own.
  git init -q "$BATS_TEST_TMPDIR/other"
  touch "$BATS_TEST_TMPDIR/other/f" && git -C "$BATS_TEST_TMPDIR/other" add f
  GIT_DIR="$BATS_TEST_TMPDIR/other/.git" GIT_INDEX_FILE="$BATS_TEST_TMPDIR/other/.git/index" fetch
  [ "$status" -eq 0 ]
  [ "$(cat "$DIR/.env")" = "X=1" ]
}

@test "refuses a git checkout on a machine without git" {
  mkdir -p "$DIR"
  git init -q "$DIR"
  mkdir -p "$DIR/src/mcp"
  printf 'services: {}\n' > "$DIR/src/compose.yaml"
  mkdir -p "$DIR/src/mcp"
  # Every command of the machine but git.
  mkdir -p "$BATS_TEST_TMPDIR/nogit"
  for f in /usr/local/bin/* /usr/bin/* /bin/*; do
    if [[ -f $f && ${f##*/} != git ]]; then ln -sf "$f" "$BATS_TEST_TMPDIR/nogit/${f##*/}"; fi
  done
  ln -sf "$BATS_TEST_TMPDIR/bin/curl" "$BATS_TEST_TMPDIR/nogit/curl"
  PATH="$BATS_TEST_TMPDIR/nogit" fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"without git there is no telling"* ]]
  [ -d "$DIR/.git" ]
}

@test "refuses a git checkout with commits that were never pushed" {
  mkdir -p "$DIR"
  git init -q "$DIR"
  mkdir -p "$DIR/src/mcp"
  printf 'services: {}\n' > "$DIR/src/compose.yaml"
  mkdir -p "$DIR/src/mcp"
  git -C "$DIR" add src/compose.yaml
  git -C "$DIR" -c user.name=t -c user.email=t@example.com commit -q -m first
  fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"unpushed commits"* ]]
}

@test "refuses a folder that holds something else" {
  mkdir -p "$DIR"
  touch "$DIR/other"
  fetch
  [ "$status" -eq 1 ]
  [[ "$output" == *"isn't proton-mcp"* ]]
  [ -f "$DIR/other" ]
}

@test "use_root points compose at src/compose.yaml" {
  fetch
  run bash -c 'source "$1"; ROOT=$2; use_root; printf "%s\n" "$COMPOSE_FILE"' _ "$BATS_TEST_DIRNAME/../install.sh" "$DIR"
  [ "$status" -eq 0 ]
  [ "$output" = "$DIR/src/compose.yaml" ]
}

@test "sourced, it defines and runs nothing" {
  run bash -c 'source "$1"; type -t fetch' _ "$BATS_TEST_DIRNAME/../install.sh"
  [ "$status" -eq 0 ]
  [ "$output" = function ]
}
