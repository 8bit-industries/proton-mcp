# 🚧 security-gate

The last job before a pipeline's deploys, and its one required check. It
fails when the change was not checked: a job failed or was cancelled, or a
check was skipped although the pipeline's paths changed. When nothing
changed, skipped checks pass.

## 🚀 Usage

```yaml
jobs:
  security-gate:
    name: 🧰 your-component
    needs: [detect-changes, scan, lint]
    if: always()
    uses: 8bit-industries/actions/.github/workflows/job.security-gate.yaml@main
    with:
      needs: ${{ toJSON(needs) }}
      detected: ${{ needs.detect-changes.outputs.detected }}
```

> ⚠️ Give it `if: always()`, and `detect-changes` and every check in
> `needs`, or it is skipped with a failed check and reports nothing.

> ℹ️ Make `🧰 your-component / 🚧 security-gate` the branch's required
> check: GitHub matches it by its whole name, emoji included.

## 🎛️ Inputs

- **`needs`**: the job's needs, always `${{ toJSON(needs) }}`.
- **`detected`**: the `detected` output of `detect-changes`.
