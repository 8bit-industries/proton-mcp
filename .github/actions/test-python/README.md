# 🐍 test-python

Proves the Python code works, not only that it is well written. It runs the
repository's [unittest](https://docs.python.org/3/library/unittest.html)
tests and reports every failing test as a finding at the line its traceback
names, with the same result box and summary as the scans and lints.

A test file is named as unittest finds it: `test_tool.py` or `tool_test.py`.
The tests run with the runner's own `python3`, in a virtual environment with
the dependencies of every `uv.lock` the repository tracks, wherever it is,
so the code under test imports what its lockfiles pin.
[uv](https://docs.astral.sh/uv/) installs them, a pinned release verified
against its SHA-256 checksum.

> ℹ️ Runs every test of the repository unless explicit paths are given. A
> directory given runs every test under it.

> ⚠️ Fails when it finds no test to run.

```yaml
test:
  name: 🧪 test / 🐍 python
  needs: [detect-changes]
  if: needs.detect-changes.outputs.detected == 'true'
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      with:
        persist-credentials: false
    - uses: 8bit-industries/actions/.github/actions/test-python@main
      with:
        # Optional. Directories or files whose tests to run, one per line: a
        # test file or a directory. Default: the whole repository.
        paths: .
```

## ⚙️ Configuring the tests

There is no configuration file to write: unittest reads none, and this
action adds none. A repository shapes its Python tests in its pipeline, its
lockfiles and the tests themselves.

- **Which tests run**
  is set in the pipeline: a job that calls this action runs them, and
  `paths` limits them to some directories or files.
- **What the tests import**
  is what every tracked `uv.lock` locks, installed into one virtual
  environment as `uv sync --frozen` installs it: exactly the locked
  versions, each checked against its hash in the lockfile, so every run
  tests the same code the dependency scan checks. Declare the dependencies
  in the `pyproject.toml` beside the lockfile and write it with `uv lock`.
- **Only the dependencies are installed**,
  never the project itself, so a repository of scripts needs no package
  layout.
- **Only wheels are installed**,
  never a source distribution, whose build script would run on every
  install. A dependency published only as source fails to install.
- **Where the tests live**
  is up to the repository. A common layout keeps them beside the code, as
  `tests/scripts/test_tool.py` for `src/scripts/tool.py`, and puts the code
  on the import path in the test itself.
- **A file's own setup**
  goes in `setUpModule` and `setUpClass`, run once, and in `setUp`, run
  before each test.

> ⚠️ Each test file is run by its path, so its directories must be
> importable names: `tests/scripts/test_tool.py`, not
> `tests/my-scripts/test_tool.py`.

> ℹ️ Without a `uv.lock`, the tests run with the standard library only and
> nothing is downloaded.

> ⚠️ A `requirements.txt` is not read. Move its pins to a `pyproject.toml`
> and run `uv lock`.

> ℹ️ On a workstation the virtual environment is kept between runs and made
> again only when the Python version or a lockfile changes.

> ⚠️ On Debian and Ubuntu, python3 makes a virtual environment only with
> the `python3-venv` package installed. Without it the action fails and says
> so.
