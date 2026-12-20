# 🐍 lint-python

Catches bugs and style drift in Python code, and checks its formatting. Runs
[ruff](https://docs.astral.sh/ruff/) 0.17.8 through the official
[ruff-action](https://github.com/astral-sh/ruff-action), once to lint and
once to check the formatting.

## 🚀 Usage

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
```

## 🎛️ Inputs

- **`python`**: runs the lint and the format check; on by default.

## ⚙️ Configuration

- **Config**
  `.github/configs/ruff.toml`, from
  [`template.ruff.toml`](template.ruff.toml). Without it, ruff's defaults.
  Its paths are read from the repository's root.
- **Leave a path out**
  with `extend-exclude` in the config.
- **Silence one finding**
  with `# noqa: <code>` on its line, or `lint.per-file-ignores` in the
  config.
