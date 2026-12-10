# 🐍 lint-python

Keeps Python code correct, secure and consistently formatted. It reports
syntax errors, undefined names, likely bugs, insecure calls such as `eval`,
`pickle` or `shell=True`, outdated syntax and unsorted imports, and every
file the formatter would change, all with
[Ruff](https://docs.astral.sh/ruff/). It identifies the Python files itself,
by `.py` or `.pyi` or by a python first line, so none is overlooked.

> ℹ️ Lints the whole repository unless explicit paths are given, less the
> paths its exclusions leave out.

> ⚠️ Fails when it finds no Python file to lint.

> ⚠️ Formatting is part of the check: a file `ruff format` would change is a
> finding, like a lint finding.

```yaml
- uses: 8bit-industries/actions/.github/actions/lint-python@main
  with:
    # Optional. Directories or files to lint, one per line.
    # Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/python-linter.toml`
  ([Ruff](https://docs.astral.sh/ruff/configuration/), in `ruff.toml`'s
  format) holds the rules, the target Python version, the line length and
  the formatting, for the lint and the format check alike. A repository's
  own file replaces the default. The default selects Ruff's own rules plus
  warnings, import order, likely bugs, outdated syntax, simplifications and
  [security checks](https://docs.astral.sh/ruff/rules/#flake8-bandit-s),
  and allows `assert` in tests.
- **Exclusions:**
  `.github/configs/python-linter.ignore`
  holds the paths that are not linted at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which leaves out virtual environments
  and installed packages a repository tracks (`.venv`, `venv`,
  `__pypackages__`, `site-packages`).

To exempt a single line, end it with `# noqa: <code>`, with the reason.

> ℹ️ The configuration is read from `.github/configs/` only. A
> `[tool.ruff]` table in `pyproject.toml` is not read, so the check before a
> commit and the pipeline always agree.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/python-linter.toml   (org default)
    exclusions  .github/configs/python-linter.ignore (added to the org default)
    ! skipped   3 files: vendor/**
```

On a workstation, the same check fixes what Ruff can fix and formats the
files first, then reports what is left:

```bash
~/your-clone-of-this-repository/.github/scripts/run-action.sh lint-python --env FIX=true
```
