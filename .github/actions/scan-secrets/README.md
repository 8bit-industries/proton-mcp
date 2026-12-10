# 🤫 scan-secrets

Detects passwords, keys and tokens before they spread. It examines the
entire git history of the given paths, on every branch and tag, rather than
the latest commit alone, so a secret that was committed and later removed is
still found. Findings are redacted in the log.

> ℹ️ Scans the history of the whole repository unless explicit paths are
> given, less the paths its exclusions leave out.

> ⚠️ Fails when no commit touches its paths, once the exclusions are left
> out.

> ⚠️ Fails when a path, or a pattern of the exclusions, contains a space:
> it cannot be given to the scan.

> ⚠️ Needs a checkout with `fetch-depth: 0`. A shallow clone scans only the
> history it fetched.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-secrets@main
  with:
    # Optional. Paths whose history is scanned, one per line.
    # Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/secret-scanner.toml`
  ([gitleaks](https://github.com/gitleaks/gitleaks#configuration)) holds the
  rules and every accepted finding, as an allowlist with its reason. A
  repository's own file replaces the default.
- **Public repositories:**
  a public repository reads `.github/configs/secret-scanner.public.toml` by
  default, which also fails when a file names a private repository of the
  maintainers, and lists the public ones it allows. A private repository
  about to go public commits its own copy of it, which comes first, so it is
  checked as public before it is. A repository that runs Copies has it as
  its `.github/configs/secret-scanner.toml`.
- **Exclusions:**
  `.github/configs/secret-scanner.ignore`
  holds the paths whose history is not scanned at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty: a secret is a secret
  wherever it was committed.

> ⚠️ Retain `useDefault = true` in a replacement configuration, or none of
> the built-in rules run.

> ℹ️ The check before a commit also scans the staged changes, and leaves out
> the same paths there.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/secret-scanner.toml    (org default)
    exclusions  .github/configs/secret-scanner.ignore  (added to the org default)
    ! skipped   3 files: tests/fixtures/**
```
