# 🐚 test-shell

Proves the shell scripts work, not only that they are well written. It runs
the [Bats](https://github.com/bats-core/bats-core) tests of the repository's
shell scripts and reports every failing test as a finding at its line, with
the same result box and summary as the scans and lints.

A script's test is the `.bats` file beside it: `deploy.sh` is tested by
`deploy.bats`. A `.bats` file with no script beside it tests the repository
as a whole, such as a check that every script has a test, and runs whenever
any test runs.

The test files run side by side, one per processor, through
[GNU parallel](https://www.gnu.org/software/parallel/), so a suite of many
files finishes sooner. The tests inside one file run in order.

> ℹ️ Runs every test of the repository unless explicit paths are given. A
> script given runs the test beside it.

> ⚠️ Fails when it finds no test to run.

```yaml
test:
  name: 🧪 test / 🐚 shell
  needs: [detect-changes]
  if: needs.detect-changes.outputs.detected == 'true'
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      with:
        persist-credentials: false
    - uses: 8bit-industries/actions/.github/actions/test-shell@main
      with:
        # Optional. Directories or files whose tests to run, one per line: a
        # test, a script, or a directory. Default: the whole repository.
        paths: .
        # Optional. Seconds one test may take; a test that runs longer
        # fails. 0 for no limit. Default: 300. A repository that needs
        # longer sets BATS_TEST_TIMEOUT in its helper instead, which the
        # pre-commit hook reads too.
        timeout: 300
```

## ⚙️ Configuring the tests

There is no configuration file to write: Bats reads none, and this action
adds none. A repository shapes its shell tests in its pipeline and in the
tests themselves.

- **Which tests run**
  is set in the pipeline: a job that calls this action runs them, and
  `paths` limits them to some directories or files. A script runs the
  `.bats` file beside it.
- **Shared setup**
  goes in a helper of the repository's own, such as `tests/helper.bash`,
  that every test file loads. Variables Bats reads go there too.
- **A test that hangs**
  fails after 300 seconds and names the test. The limit covers a test with
  its `setup` and `teardown`, not `setup_file`. A repository that needs
  longer sets `BATS_TEST_TIMEOUT` at the top of its helper: it wins over the
  `timeout` input, and the pre-commit hook, which takes no input, reads it
  too. Ending a test needs `ps` or `pkill`; without both, the tests run
  with no limit and a warning says so.
- **No terminal**
  where `setsid` exists (Linux): a test that reaches for one fails at once,
  as on a runner, instead of being stopped by it. macOS has no `setsid`,
  so there a test that reads the terminal still waits.
- **A file's own setup**
  goes in `setup_file`, run once before its first test, and in `setup`, run
  before each test.
- **Tests of the repository as a whole**
  go in a `.bats` file with no script of the same name beside it, such as
  `tests/conventions.bats`. It runs whenever any test runs.

> ⚠️ A `.bats` file named after a script beside it is that script's test,
> not the repository's: next to a `tests/conventions.sh`,
> `tests/conventions.bats` runs only when that script is tested.

> ⚠️ Test files run at the same time. Two tests that write to the same
> fixed path, such as `/tmp/output`, overwrite each other's files: write
> under `$BATS_TEST_TMPDIR`, which Bats creates for each test.

```bash
# tests/helper.bash: loaded at the top of every test file.
bats_require_minimum_version 1.5.0

# Only when a test needs longer than the default 300 seconds.
BATS_TEST_TIMEOUT=900
```

> ⚠️ Bats reads `BATS_TEST_TIMEOUT` before `setup` runs. Load the helper at
> the top of the test file, not inside `setup`, or the timeout is ignored.

```bash
#!/usr/bin/env bats
# scripts/deploy.bats: the tests of scripts/deploy.sh beside it.

# At the top of the file, so the helper is loaded before each test starts.
load ../tests/helper

setup_file() {
  # Once, before the first test of this file.
  export FIXTURES="$BATS_FILE_TMPDIR/fixtures"
  mkdir -p "$FIXTURES"
}

setup() {
  # Before each test, in a directory of its own.
  cd "$BATS_TEST_TMPDIR" || return
}

@test "deploys the build" {
  run "$BATS_TEST_DIRNAME/deploy.sh" --dry-run
  [ "$status" -eq 0 ]
}
```

The same tests run on a workstation, from a clone of this repository, at
the root of the repository to test (see [Before a commit](../../../README.md#-before-a-commit)):

```bash
# Every test, as the pipeline runs them.
~/your-clone-of-this-repository/.github/scripts/run-action.sh test-shell
# Only the tests of these files, and the tests of the repository as a whole.
~/your-clone-of-this-repository/.github/scripts/run-action.sh test-shell --paths-from-args scripts/deploy.sh
```
