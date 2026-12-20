# 🐚 lint-shell

Catches bugs in shell scripts: unquoted variables, wrong tests, unreachable
code. Runs [shellcheck](https://www.shellcheck.net) 0.12.0 on every tracked
`*.sh`, `*.bash` and `*.bats` file and every file with a shell shebang, from its
release checked against a pinned sha256, as it publishes no action.

## 🚀 Usage

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
    with:
      shell-exclude: |
        vendor/**
```

## 🎛️ Inputs

- **`shell`**: runs the lint; on by default.
- **`shell-exclude`**
  (`exclude` on the action): files or directories left out, one git
  pathspec glob per line.

## ⚙️ Configuration

- **Config**
  `.github/configs/.shellcheckrc`, from
  [`template.shellcheckrc`](template.shellcheckrc). Without it,
  shellcheck's defaults.
- **Leave a path out**
  with `shell-exclude`: shellcheck lints only the files it is given.
- **Silence one finding**
  with `# shellcheck disable=SC<code>` above its line, or `disable=` in the
  config for every file.

## 💻 Before a push

The `lint-shell` hook of this repository runs the same lint on a machine,
over the same files and with the same config, with shellcheck's
[image](https://hub.docker.com/r/koalaman/shellcheck) at the same release,
pinned by its digest. Its `args` are the globs of `shell-exclude`.

> ⚠️ The hook needs [Docker](https://docs.docker.com/engine/install/).
