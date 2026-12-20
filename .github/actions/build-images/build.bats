#!/usr/bin/env bats
# build.sh: every image built and saved, with a stub for docker that logs
# its calls and writes the tar `docker save` would.

setup() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/docker" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$DOCKER_LOG"
if [[ $1 == save ]]; then touch "$3"; fi
if [[ $1 == build && $6 == src/broken ]]; then exit 1; fi
exit 0
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/docker"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH" DOCKER_LOG="$BATS_TEST_TMPDIR/docker.log"
  export IMAGES="$BATS_TEST_TMPDIR/images.json" IMAGES_DIR="$BATS_TEST_TMPDIR/images"
}

@test "builds and saves every image, in order" {
  printf '[{"name":"a","context":"src/a","tag":"a:ci","platform":"linux/amd64"},{"name":"b","context":"src/b","tag":"b:ci","platform":"linux/arm64"}]\n' > "$IMAGES"
  run "$BATS_TEST_DIRNAME/build.sh"
  [ "$status" -eq 0 ]
  [ -f "$IMAGES_DIR/a.tar" ]
  [ -f "$IMAGES_DIR/b.tar" ]
  [ "$(cat "$DOCKER_LOG")" = "build --platform linux/amd64 --tag a:ci src/a
save --output $IMAGES_DIR/a.tar a:ci
build --platform linux/arm64 --tag b:ci src/b
save --output $IMAGES_DIR/b.tar b:ci" ]
}

@test "stops at the first build that fails" {
  printf '[{"name":"x","context":"src/broken","tag":"x:ci","platform":"linux/amd64"},{"name":"b","context":"src/b","tag":"b:ci","platform":"linux/amd64"}]\n' > "$IMAGES"
  run "$BATS_TEST_DIRNAME/build.sh"
  [ "$status" -ne 0 ]
  [ ! -f "$IMAGES_DIR/b.tar" ]
}
