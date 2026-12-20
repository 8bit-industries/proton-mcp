#!/usr/bin/env bats
# prepare.sh: the config's checks, from a fixture repository, with a stub
# for docker.

setup() {
  repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/.github/configs" "$repo/src/app" "$BATS_TEST_TMPDIR/bin"
  touch "$repo/src/app/Dockerfile"
  cd "$repo" || return 1
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/docker"
  chmod +x "$BATS_TEST_TMPDIR/bin/docker"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export RUNNER_TEMP="$BATS_TEST_TMPDIR" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output"
  config=.github/configs/image-builder.yaml
}

@test "writes the images, each with linux/amd64 when it names no platform" {
  printf 'images:\n  - name: app\n    context: src/app\n    tag: app:ci\n' > "$config"
  run "$BATS_TEST_DIRNAME/prepare.sh"
  [ "$status" -eq 0 ]
  grep -qx "images=$RUNNER_TEMP/build-images.images.json" "$GITHUB_OUTPUT"
  [ "$(jq -c . "$RUNNER_TEMP/build-images.images.json")" = '[{"name":"app","context":"src/app","tag":"app:ci","platform":"linux/amd64"}]' ]
}

@test "fails without a config" {
  run "$BATS_TEST_DIRNAME/prepare.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no .github/configs/image-builder.yaml"* ]]
}

@test "fails when the config lists no images" {
  printf 'images: []\n' > "$config"
  run "$BATS_TEST_DIRNAME/prepare.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"lists no images"* ]]
}

@test "names every mistake at once" {
  printf 'images:\n  - name: App\n    context: src/none\n  - name: app2\n    context: ../out\n    tag: x\n    platform: amd64\n' > "$config"
  run "$BATS_TEST_DIRNAME/prepare.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"image App: its name is not lower case"* ]]
  [[ "$output" == *"image App: no tag"* ]]
  [[ "$output" == *"image App: no Dockerfile in src/none"* ]]
  [[ "$output" == *"image app2: platform amd64 is not os/arch"* ]]
  [[ "$output" == *"image app2: context ../out is not a folder of the checkout"* ]]
}

@test "fails when two images share a name" {
  printf 'images:\n  - name: app\n    context: src/app\n    tag: a:ci\n  - name: app\n    context: src/app\n    tag: b:ci\n' > "$config"
  run "$BATS_TEST_DIRNAME/prepare.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"image app: listed twice"* ]]
}
