# 📜 scan-workflows

Finds security issues in GitHub Actions workflows and actions: script
injection, unpinned actions, credentials left in a checkout. Runs
[zizmor](https://docs.zizmor.sh) 1.33.1 through the official
[zizmor-action](https://github.com/zizmorcore/zizmor-action).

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
```

## 🎛️ Inputs

- **`workflows`**: runs the scan; on by default.

## ⚙️ Configuration

- **Config**
  `.github/configs/zizmor.yml`, from
  [`template.zizmor.yml`](template.zizmor.yml). Without it, zizmor's
  defaults, which flag an action called at `@main`: allow ours with
  `"8bit-industries/*": ref-pin` under `rules.unpinned-uses.config.policies`.
- **Leave a path out:** not needed; zizmor reads only workflows and actions.
- **Silence one finding**
  with `# zizmor: ignore[<audit>]` on its line, or under
  `rules.<audit>.ignore` in the config.
