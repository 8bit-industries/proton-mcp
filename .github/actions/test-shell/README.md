# 🧪 test-shell

Runs the repository's shell tests: every `*.bats` tracked by git, with
[bats-core](https://github.com/bats-core/bats-core) 1.14.0 and its
[bats-support](https://github.com/bats-core/bats-support) and
[bats-assert](https://github.com/bats-core/bats-assert) libraries. A script
of ours installs them into the runner's tool cache, without `sudo`, each
release checked against its sha256: the official bats-action needs `sudo`,
which a self-hosted runner's user may not have. A runner that keeps its
tool cache installs them once per version.

## 🚀 Usage

Through the test reusable workflow, which runs it when switched on:

```yaml
jobs:
  test:
    name: 🧪 test
    needs: [detect-changes]
    if: needs.detect-changes.outputs.detected == 'true'
    uses: 8bit-industries/actions/.github/workflows/job.test.yaml@main
    with:
      shell: true
      shell-exclude: |
        vendor/**
```

> ⚠️ Fails when switched on and there is no `*.bats` to run.

## 🎛️ Inputs

- **`shell`**: runs the tests; off by default.
- **`shell-exclude`**
  (`exclude` on the action): test files or directories left out, one git
  pathspec glob per line.

## ⚙️ Configuration

- **Config:** none; bats has no config file.
- **Leave a path out**
  with `shell-exclude`: bats runs only the files it is given.
- **Silence one test**
  with `skip "reason"` at its top.

> ℹ️ A test loads the libraries with `bats_load_library bats-assert`, from
> `BATS_LIB_PATH`, which the action sets.
