# 🐛 scan-code

Finds security issues in the code: injection, weak crypto, unsafe
deserialisation. Runs [opengrep](https://github.com/opengrep/opengrep) 2.2.0
with the security rules of
[opengrep-rules](https://github.com/opengrep/opengrep-rules) for each
language the repository holds, installed with opengrep's signed install
script, as it publishes no action.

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

> ⚠️ Any finding fails the scan, whatever its severity.

## 🎛️ Inputs

- **`code`**: runs the scan; on by default.

## ⚙️ Configuration

- **Config**
  none: opengrep has no config file. Rules of your own go in
  `.github/configs/opengrep/`, in
  [opengrep's rule format](https://semgrep.dev/docs/writing-rules/rule-syntax).
- **Leave a path out**
  with `.semgrepignore` at the repository's root, from
  [`template.semgrepignore`](template.semgrepignore). It replaces
  opengrep's built-in list, so keep the lines you still want.
- **Silence one finding**
  with `# nosemgrep: <rule-id>` on its line.

> ℹ️ The rule `third-party-action-not-pinned-to-commit-sha` is left out: the
> [workflow scan](../scan-workflows/README.md) checks how every action is
> pinned, with the repository's own policy in `.github/configs/zizmor.yml`.
