# 🕸️ scan-dependencies

Finds dependencies with known vulnerabilities, from every lockfile, in the
[OSV](https://osv.dev) database. Runs
[osv-scanner](https://google.github.io/osv-scanner/) through the official
[osv-scanner-action](https://github.com/google/osv-scanner-action) 2.8.0.

## 🚀 Usage

```yaml
jobs:
  scan:
    name: 🛡️ scan
    permissions:
      contents: read
      pull-requests: read # gitleaks lists the commits of a pull request
    uses: 8bit-industries/actions/.github/workflows/job.scan.yaml@main
    secrets:
      GITLEAKS_LICENSE: ${{ secrets.GITLEAKS_LICENSE }}
    with:
      dependencies-exclude: |
        **/examples
```

> ⚠️ Fails without a lockfile: commit one, or set `dependencies: false`.

## 🎛️ Inputs

- **`dependencies`**: runs the scan; on by default.
- **`dependencies-exclude`**
  (`exclude` on the action): directories left out, one glob per line.

## ⚙️ Configuration

- **Config**
  `.github/configs/osv-scanner.toml`, from
  [`template.osv-scanner.toml`](template.osv-scanner.toml). Without it,
  every vulnerability fails the scan.
- **Leave a path out**
  with `dependencies-exclude`: osv-scanner has no setting for it. It leaves
  out directories, not single files.
- **Silence one finding**
  with an `[[IgnoredVulns]]` entry: its id, reason and `effectiveUntil`.
