# 🧽 lint-workflows

Detects defective workflows before they run. It checks syntax, expressions
and their types, job and step references, runner labels, and the shell
script in every `run:`, using the same shellcheck release and configuration
as [lint-shell](../lint-shell/README.md). The inputs a workflow passes to an
action in the same repository are checked against that action's
definition; a composite action's own steps are not linted.

> ℹ️ Lints the whole repository unless explicit paths are given, less the
> paths its exclusions leave out. Only files tracked by git are linted.

> ⚠️ Fails when it finds no workflow to lint.

```yaml
- uses: 8bit-industries/actions/.github/actions/lint-workflows@main
  with:
    # Optional. Directories that hold workflows, or workflow files, one per
    # line. Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/workflow-linter.yaml`
  ([actionlint](https://github.com/rhysd/actionlint/blob/v1.7.12/docs/config.md))
  holds the rules and every accepted finding, for one file and one message,
  with the reason. A repository's own file replaces the default, which
  accepts only GitHub-hosted runner labels and leaves `vars.*` names
  unchecked.
- **Exclusions:**
  `.github/configs/workflow-linter.ignore`
  holds the paths that are not linted at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty.

> ℹ️ actionlint's own `.github/actionlint.yaml` is never read: the settings
> of a repository are in `.github/configs/` only.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config        .github/configs/workflow-linter.yaml    (org default)
    shellcheckrc  .github/configs/shell-linter.rc         (org default)
    exclusions    .github/configs/workflow-linter.ignore  (added to the org default)
    ! skipped     1 file: .github/workflows/upstream.yaml
```
