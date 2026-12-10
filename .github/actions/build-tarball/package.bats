#!/usr/bin/env bats
# package.sh: the assets of a release, from a fixture repository.

setup() {
  # git as on a runner: a git hook hands its commands the repository it runs
  # for (GIT_DIR, GIT_INDEX_FILE and the rest), which would override the
  # fixtures' own.
  mapfile -t git_local < <(git rev-parse --local-env-vars)
  unset "${git_local[@]}" git_local
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/src"
  cd "$repo" || return 1
  git init -q
  printf 'echo install\n' > install.sh
  printf 'code\n' > src/app.py
  printf 'untracked\n' > notes.txt
  git add install.sh src/app.py
  git -c user.name=t -c user.email=t@example.com commit -q -m first
  export VERSION=1.2.0 OUT_DIR="$BATS_TEST_TMPDIR/out"
}

@test "writes the tarball, its sha256 and install.sh" {
  run "$BATS_TEST_DIRNAME/package.sh"
  [ "$status" -eq 0 ]
  [ -f "$OUT_DIR/proton-mcp.tar.gz" ]
  [ -f "$OUT_DIR/install.sh" ]
  (cd "$OUT_DIR" && sha256sum --check --strict proton-mcp.tar.gz.sha256)
}

@test "the tarball holds the tracked files under proton-mcp/, VERSION and FILES" {
  "$BATS_TEST_DIRNAME/package.sh"
  run tar -tzf "$OUT_DIR/proton-mcp.tar.gz"
  [[ "$output" == *"proton-mcp/src/app.py"* ]]
  [[ "$output" != *"notes.txt"* ]]
  [ "$(tar -xzOf "$OUT_DIR/proton-mcp.tar.gz" proton-mcp/VERSION)" = v1.2.0 ]
  [ "$(tar -xzOf "$OUT_DIR/proton-mcp.tar.gz" proton-mcp/FILES)" = "$(printf 'FILES\nVERSION\ninstall.sh\nsrc/app.py')" ]
}

@test "the same commit gives the same bytes" {
  "$BATS_TEST_DIRNAME/package.sh"
  first=$(sha256sum < "$OUT_DIR/proton-mcp.tar.gz")
  rm -rf "$OUT_DIR"
  sleep 1
  "$BATS_TEST_DIRNAME/package.sh"
  [ "$(sha256sum < "$OUT_DIR/proton-mcp.tar.gz")" = "$first" ]
}

@test "fails without a version" {
  unset VERSION
  run "$BATS_TEST_DIRNAME/package.sh"
  [ "$status" -ne 0 ]
}
