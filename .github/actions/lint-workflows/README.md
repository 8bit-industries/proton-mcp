# 🧽 lint-workflows

Catches mistakes in GitHub Actions workflows before they run: wrong keys,
expression type errors, unknown inputs, and shell mistakes in `run:` steps.
Runs [actionlint](https://github.com/rhysd/actionlint) 1.7.12 from its
official Docker image, as it publishes no action.

## 🚀 Usage

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
```

## 🎛️ Inputs

- **`workflows`**: runs the lint; on by default.

## ⚙️ Configuration

- **Config**
  `.github/configs/actionlint.yaml`, from
  [`template.actionlint.yaml`](template.actionlint.yaml). Without it,
  actionlint's defaults.
- **Leave a path out**
  with `ignore: ['.+']` under its glob in `paths`.
- **Silence one finding**
  with a regular expression on its message under `paths.<glob>.ignore`, or
  `# shellcheck disable=SC<code>` inside a `run:` step.
