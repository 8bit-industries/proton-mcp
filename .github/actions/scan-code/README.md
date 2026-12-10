# 🐛 scan-code

Reviews source code for security defects and hazardous patterns, such as
injection, unsafe deserialisation and unquoted shell variables. It applies
only the rule sets for the languages present, which keeps the scan fast and
its findings relevant.

> ℹ️ Scans the whole repository unless explicit paths are given, less the
> paths its exclusions leave out: by default tests, build output, vendored
> code and package managers' downloads.

> ℹ️ Languages are optional. Where none are given, they are detected from
> the file extensions of the tracked files it scans, and the YAML and
> generic rule sets are added. Languages that are given are used exactly as
> given.

> ⚠️ Fails when a given language is not one it knows; the error lists the
> ones it does.

> ⚠️ Fails when it finds no file to scan, once the exclusions are left out.

> 🔒 Fails on an error, and every security rule is one, whatever its own
> severity. Warnings and notes are shown in the log, the annotations and the
> summary, and pass.

> ⚠️ Fails when the configuration holds a key it does not know, a rule
> without its reason, or a rule that the rule sets do not have.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-code@main
  with:
    # Optional. Files or directories to scan, one per line.
    # Default: the whole repository.
    paths: src
    # Optional. Languages whose rule sets are applied, for example
    # "terraform bash", and only those. Default: detected from the files.
    languages: ""
```

- **Configuration:**
  `.github/configs/code-scanner.yaml`
  removes rules and leaves rules out of some files, each with its reason
  ([Configuring the rules](#️-configuring-the-rules)). The rules are the rule
  sets of [opengrep-rules](https://github.com/opengrep/opengrep-rules).
- **One finding**
  is accepted where it is: `# nosemgrep: <rule id>` on its line, with the
  reason on the line above.
- **Exclusions:**
  `.github/configs/code-scanner.ignore`
  holds the paths that are not scanned at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, the scanner's built-in one: `test/`,
  `tests/`, `testsuite/` and `*_test.go`, `build/`, `dist/`, `vendor/`,
  `*.min.js`, `node_modules/` and the folders of other package managers and
  Python environments, and the folders of version control systems other
  than git, at any depth.

> ⚠️ The pattern format is git's, not the scanner's own ignore format. `*.py`
> leaves out the Python files at the root only; `**/*.py` leaves out every
> one.

> ℹ️ Writes its own `.semgrepignore` at the root of the repository while
> opengrep runs, where opengrep reads it, and takes it away again when the
> scan ends: one that was there comes back as it was. Keep the paths to
> leave out in `.github/configs/code-scanner.ignore`.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    rule packs  bash generic yaml (detected)
    ! skipped   14 files: **/tests/**
```

## ⚙️ Configuring the rules

The scanner reads no configuration file of its own, so this one is in a
small format of ours, applied to the rule sets before the scan. A
repository's own `.github/configs/code-scanner.yaml` replaces the default
whole: start from a copy of the default and keep what it still needs.

```yaml
remove:
  # A rule the scan does not load at all, by its id, with the reason.
  json.npm.security.package-dependencies-check: >-
    The lockfile pins every version, and the dependency scan checks it.

exclude:
  # A rule the scan does not apply to some files, with the reason and the
  # files as git globs.
  typescript.react.best-practice.react-props-spreading:
    reason: A story spreads its args onto the component.
    paths:
      - "**/*.stories.tsx"
```

- **A rule's id**
  is the one a finding shows, such as
  `javascript.lang.security.audit.unsafe-dynamic-method`.
- **The globs**
  are matched against the tracked files, as the exclusions are: `*` stays
  within a directory, `**` crosses directories.
- **The default**
  removes the rule on pinning third-party actions, which the workflow scan
  checks instead, and the rule on version ranges in `package.json`, as the
  lockfile pins every version and the dependency scan checks it. It leaves
  the rules on untranslated text and on spreading props out of stories and
  the Storybook set-up, which render sample data and ship to nobody.

> 🔒 Every security rule is an error, whatever its own severity, and no
> configuration changes that. A security finding is fixed, accepted where it
> is with its reason, or its rule removed by its id with its reason, where a
> review sees it.

> ℹ️ The heading names the configuration, `(repository's own)` or
> `(org default)`, and every rule it removes or narrows:
>
> ```text
>   info:
>     config      .github/configs/code-scanner.yaml  (org default)
>     ! removed   2 rules: json.npm.security.package-dependencies-check, …
>     ! narrowed  2 rules on 98 files: typescript.react.best-practice.react-props-spreading, …
> ```
