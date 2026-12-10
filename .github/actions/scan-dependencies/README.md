# 🕸️ scan-dependencies

Reports known vulnerabilities in the libraries a repository depends on. It
locates every lockfile under the given paths and checks each pinned version
against a public advisory database, so a vulnerable package is reported on
the first pipeline run after its advisory is published.

> ℹ️ Scans the whole repository unless explicit paths are given, less the
> paths its exclusions leave out.

> ⚠️ Fails when it finds no lockfile to scan. Disable it in a repository
> that has none.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-dependencies@main
  with:
    # Optional. Directories searched for lockfiles, recursively, one per
    # line. Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/dependency-scanner.toml`
  ([osv-scanner](https://google.github.io/osv-scanner/configuration/)) holds
  every accepted vulnerability, only with its reason and an `ignoreUntil`
  date, after which it fails the scan again. A repository's own file
  replaces the default.
- **Exclusions:**
  `.github/configs/dependency-scanner.ignore`
  holds the paths that are not searched for lockfiles, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories,
  such as a directory of test fixtures. It adds to the action's own list,
  which is empty.

> ℹ️ When the exclusions leave a file out, the scan is given the
> directories and files they leave in, each searched recursively, rather
> than the paths themselves. A directory that is not tracked by git is then
> not searched.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/dependency-scanner.toml    (org default)
    exclusions  .github/configs/dependency-scanner.ignore  (added to the org default)
    ! skipped   2 files: tests/fixtures/**
```
