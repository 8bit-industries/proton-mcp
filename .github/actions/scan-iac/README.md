# 🏗️ scan-iac

Detects insecure infrastructure before it is deployed. It checks Terraform,
Dockerfiles, Helm charts, and Kubernetes, CloudFormation and Azure Resource
Manager templates for misconfigurations such as public buckets, open ports
and containers running as root, and fails on high and critical findings.

> ℹ️ Scans the whole repository unless explicit paths are given, less the
> paths its exclusions leave out.

> ⚠️ Fails when it finds no infrastructure code to scan, once the
> exclusions are left out. Disable it in a repository that has none.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-iac@main
  with:
    # Optional. Files or directories to scan, one per line.
    # Default: the whole repository.
    paths: src
```

- **Configuration:**
  `.github/configs/iac-scanner.yaml`
  ([trivy's ignore file](https://trivy.dev/latest/docs/configuration/filtering/#trivyignoreyaml),
  in its YAML form) holds every finding accepted across the repository: its
  id, the reason as its `statement`, optionally the `paths` it applies to,
  and an `expired_at` date, after which it fails the scan again. The
  default accepts none. A repository's own file replaces the default.
- **Exclusions:**
  `.github/configs/iac-scanner.ignore`
  holds the paths that are not scanned at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty.

```yaml
# .github/configs/iac-scanner.yaml
misconfigurations:
  - id: AWS-0086
    statement: every bucket under website/ is public on purpose, it serves the website
    paths:
      - "website/**"
    expired_at: 2027-06-30
```

> ℹ️ The `paths` of an accepted finding are read relative to each path the
> scan is given: relative to the repository with the default, `.`, but
> relative to `src` when the scan is given `src`.

> ⚠️ `.github/configs/iac-scanner.ignore` holds paths, not finding ids. A
> repository that listed accepted finding ids there moves them to
> `.github/configs/iac-scanner.yaml`, each with its statement.

To exempt a single finding, place `#trivy:ignore:<id>` on the line above
it, or above its resource to cover the whole resource, with the reason on
the line above that.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one:

```text
  info:
    config      .github/configs/iac-scanner.yaml    (org default)
    exclusions  .github/configs/iac-scanner.ignore  (added to the org default)
    ! skipped   4 files: examples/**
```
