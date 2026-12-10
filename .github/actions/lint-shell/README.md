# 🐚 lint-shell

Keeps shell scripts correct and portable. It reports unquoted variables,
ignored failures, word splitting and syntax that fails on another shell. It
identifies every script itself, by file extension or by a sh, bash, dash,
ksh or bats first line, so none is overlooked. Tests written for
[Bats](https://github.com/bats-core/bats-core) (`.bats`) are linted with the
scripts they test.

> ℹ️ Lints the whole repository unless explicit paths are given, less the
> paths its exclusions leave out.

> ⚠️ Fails when it finds no shell script to lint.

```yaml
- uses: 8bit-industries/actions/.github/actions/lint-shell@main
  with:
    # Optional. Directories or files to lint, one per line.
    # Default: the whole repository.
    paths: .
    # Optional. Lowest level reported and failed on: error, warning, info or
    # style. Default: warning.
    severity: warning
```

- **Configuration:**
  `.github/configs/shell-linter.rc`
  ([shellcheck](https://github.com/koalaman/shellcheck/wiki/Directive#shellcheckrc-file))
  holds the rules. A repository's own file replaces the default.
- **Exclusions:**
  `.github/configs/shell-linter.ignore`
  holds the paths that are not linted at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty.

To exempt a single line, place `# shellcheck disable=SC<code>` above it,
with the reason.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/shell-linter.rc      (org default)
    exclusions  .github/configs/shell-linter.ignore  (added to the org default)
    ! skipped   12 files: vendor/**, tests/fixtures/**
```
