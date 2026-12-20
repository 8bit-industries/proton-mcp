# 🏗️ scan-iac

Finds misconfigurations in infrastructure as code: Terraform, Dockerfiles,
Kubernetes, Helm, CloudFormation. Runs [trivy](https://trivy.dev) 0.77.0
through the official
[trivy-action](https://github.com/aquasecurity/trivy-action).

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

> 🔒 Pinned to a commit and a fixed trivy release, never `latest`: most of
> trivy-action's tags were rewritten to steal credentials in March 2026
> ([GHSA-69fq-xp46-6x23](https://github.com/advisories/GHSA-69fq-xp46-6x23)).

## 🎛️ Inputs

- **`iac`**: runs the scan; on by default.

## ⚙️ Configuration

- **Config**
  `.github/configs/trivy.yaml`, from
  [`template.trivy.yaml`](template.trivy.yaml). Without it, every
  misconfiguration fails the scan.
- **Leave a path out**
  with `scan.skip-dirs` or `scan.skip-files` in the config.
- **Silence one finding**
  with `#trivy:ignore:<id>` on the line above it, or its id in
  `.github/configs/.trivyignore`, from
  [`template.trivyignore`](template.trivyignore).
