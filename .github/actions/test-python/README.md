# 🐍 test-python

Proves the Python code works, not only that it is well written. It runs
every `test_*.py` and `*_test.py` tracked by git with
[unittest](https://docs.python.org/3/library/unittest.html), with the
dependencies every tracked `uv.lock` pins. Installs
[uv](https://docs.astral.sh/uv/) with the official
[setup-uv](https://github.com/astral-sh/setup-uv).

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
      python: true
      python-exclude: |
        vendor/**
```

> ⚠️ Fails when switched on and there is no test file to run.

> ⚠️ Each test file is run by its path, so its directories must be
> importable names: `tests/scripts/test_tool.py`, not
> `tests/my-scripts/test_tool.py`.

> ℹ️ The tests always run with the runner's `python3`: with a `uv.lock`, in
> an environment of it that holds what the lockfiles pin, and without one,
> with the standard library only. uv downloads no other Python.

## 🎛️ Inputs

- **`python`**: runs the tests; off by default.
- **`python-exclude`**
  (`exclude` on the action): test files or directories left out, one git
  pathspec glob per line.

## ⚙️ Configuration

- **Config:** none; unittest has no config file.
- **Dependencies**
  come from every tracked `uv.lock`, installed into one virtual environment
  with `uv sync --frozen`: the locked versions, without the projects
  themselves. Declare them in the `pyproject.toml` beside the lockfile and
  write it with `uv lock`.
- **Leave a path out**
  with `python-exclude`: unittest runs only the files it is given.
- **Silence one test**
  with `@unittest.skip("reason")` above it.
