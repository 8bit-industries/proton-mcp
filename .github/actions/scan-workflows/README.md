# 📜 scan-workflows

Hardens the pipeline itself. It audits every workflow and composite action
for the weaknesses attackers exploit: untrusted input injected into scripts,
actions not pinned to a commit, credentials left in a checkout, and
permissions broader than a job requires. The Dependabot configuration and
the pre-commit configuration are audited with them.

> ℹ️ Scans the whole repository unless explicit paths are given, less the
> paths its exclusions leave out. Only files tracked by git are scanned.

> ⚠️ Fails when it finds no workflow or action to scan.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-workflows@main
  with:
    # Optional. Directories, or workflow and action files, one per line.
    # Default: the whole repository.
    paths: .
    # Optional. Token for the audits that look up the actions and pre-commit
    # hooks in use online. They are omitted when it cannot read one of
    # those repositories.
    # Default: the job's own token.
    github-token: ${{ github.token }}
```

- **Configuration:**
  `.github/configs/workflow-scanner.yaml`
  ([zizmor](https://docs.zizmor.sh/configuration/)) holds the rules and the
  findings accepted across the repository. A repository's own file replaces
  the default.
- **Exclusions:**
  `.github/configs/workflow-scanner.ignore`
  holds the paths that are not scanned at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty.

The default configuration permits `8bit-industries` reusable workflows and
actions at a branch or tag such as `@main` in place of a pinned commit, and
switches off the audit that suggests GitHub's self-repository syntax, which
the workflow lint rejects.

> ⚠️ Retain both rules in a replacement. Without the first, every
> `uses: 8bit-industries/…@main` line in your own workflows fails the scan.
> Without the second, the scan suggests syntax that fails
> [lint-workflows](../lint-workflows/README.md).

A public repository's own token cannot read a private repository it
names, such as the one these actions and their pre-commit hooks come from.
The scan then omits the online audits, names the repositories it cannot read
in the log, and still runs every other audit over every file.

To exempt a single finding, place `# zizmor: ignore[<audit>]` on its line,
with the reason on the line above.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/workflow-scanner.yaml    (org default)
    exclusions  .github/configs/workflow-scanner.ignore  (added to the org default)
    ! skipped   1 file: vendor/**
```
