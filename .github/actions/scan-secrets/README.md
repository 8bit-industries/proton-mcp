# 🤫 scan-secrets

Finds passwords, keys and tokens in the commits of a push or pull request.
Runs [gitleaks](https://github.com/gitleaks/gitleaks) 8.30.1 through the
official [gitleaks-action](https://github.com/gitleaks/gitleaks-action).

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

> ⚠️ Fails in a repository of an organisation without the
> `GITLEAKS_LICENSE` secret. Run [`gitleaks-license.sh`](gitleaks-license.sh)
> once to request the free key and store it for the organisation.

> ⚠️ Fails on a pull request from a fork: GitHub gives it no secrets, so
> gitleaks-action has no licence key.

## 🎛️ Inputs

- **`secrets`**: runs the scan; on by default.
- **`GITLEAKS_LICENSE`**: the secret with the gitleaks-action licence key.

## ⚙️ Configuration

- **Config**
  `.github/configs/.gitleaks.toml`, from
  [`template.gitleaks.toml`](template.gitleaks.toml). Without it, gitleaks'
  own rules.
- **Leave a path out**
  with `paths` in an `[[allowlists]]` table, as regular expressions.
- **Silence one finding**
  with `gitleaks:allow` on its line, or its fingerprint in
  `.gitleaksignore` at the repository's root, from
  [`template.gitleaksignore`](template.gitleaksignore).

> ℹ️ A push scans its commits, a pull request its commits (past 30 of them,
> all of them again with the hook's script), a manual run or a schedule the
> whole history. Other events fail: gitleaks-action supports no other.

## 💻 Before a push

The `scan-secrets` hook of this repository runs the same scan on a
machine: the commits a push sends, as the pipeline scans those of a push
or pull request, with the same config and `.gitleaksignore`, and gitleaks'
[image](https://hub.docker.com/r/zricethezav/gitleaks) at the same
release, pinned by its digest. Run by hand, it scans the commits no remote
branch has yet.

> ⚠️ The hook needs [Docker](https://docs.docker.com/engine/install/).
