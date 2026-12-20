# 🪝 lint-hooks

Keeps every pipeline in shape, and the checks a machine runs before a
push the same as the pipeline's. It fails when a pipeline lacks one of the
four jobs every pipeline has, and when the repository's
`.pre-commit-config.yaml` and its pipelines hold different checks: every
scan, lint and test a pipeline runs, but the image scan, needs a hook of
the same name, and no other hook may name a check. Each hook must also run
its check as the pipeline does: over every file, at the same version, with
the same config files.

## 🚀 Usage

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
```

Start the repository's `.pre-commit-config.yaml` from
[`template.pre-commit-config.yaml`](template.pre-commit-config.yaml), and
remove the hooks of the checks its pipelines switch off.

> ⚠️ Fails when a pipeline calls no `job.detect-changes.yaml`,
> `job.scan.yaml`, `job.lint.yaml` or `job.security-gate.yaml`.

> ⚠️ Fails when the repository has a pipeline and no
> `.pre-commit-config.yaml`.

> ⚠️ Fails when a hook before a push checks only the changed files. Set
> `always_run: true` and `pass_filenames: false` on it.

> ⚠️ Fails when a tool's hook runs another version than its action pins.
> Set its `rev`, or its image's tag, to the version the message names.

> ⚠️ Fails when a hook and the repository's `.github/configs/` disagree on a
> config file. Pass the file the repository has; remove the one it hasn't.

> ⚠️ Fails when a hook leaves out other files than its pipeline's
> `shell-exclude` or `dependencies-exclude`. Give the hook the same globs.

> ⚠️ Fails when `8bit-industries/actions` is pinned behind `main`, which
> every merge there does. Move the pin with
> `pre-commit autoupdate --freeze --repo https://github.com/8bit-industries/actions`.

## 🎛️ Inputs

- **`hooks`**: runs the lint; on by default.

## 🔍 How it checks

- **Every pipeline,**
  each `.github/workflows/pipeline.*.yaml`, has a job that calls each of
  the four reusable workflows, whatever its id.
- **A pipeline's checks**
  are the subjects its calls of `job.scan.yaml`, `job.lint.yaml` and
  `job.test.yaml` run: a scan or lint unless switched off, a test only when
  switched on, the image scan never. Every `pipeline.*.yaml` counts.
- **A hook's check**
  is its `alias`, or its `id` without one, such as `scan-secrets` or
  `lint-shell`: the name of the check's action. Hooks with another name,
  such as `check-yaml`, are left alone.
- **Every file:**
  a hook that runs before a push sets `always_run: true` and
  `pass_filenames: false`, so it checks the whole repository, as the
  pipeline does, and not only the files the pushed commits change.
- **Before a push only:**
  `default_install_hook_types` and `default_stages` are `[pre-push]`, and
  no check hook sets other `stages:`.
- **The same version:**
  a tool's hook runs the version its action pins: its `rev`, or the tag of
  its image, with or without a leading `v`. A `rev` frozen at a commit
  counts by the release in its `# frozen:` comment. The pins are read from
  the actions the lint runs with.

  | Check | Hook | Pinned in its action as |
  |---|---|---|
  | `🛡️ scan / 🤫 secrets` | gitleaks' `rev` | `GITLEAKS_VERSION` |
  | `🛡️ scan / 📜 workflows` | zizmor's `rev` | `version` |
  | `🛡️ scan / 🕸️ dependencies` | osv-scanner's `rev` | the comment on its `uses:` |
  | `🛡️ scan / 🏗️ iac` | the tag of `aquasec/trivy` | `version` |
  | `🧹 lint / 🧽 workflows` | actionlint's `rev` | the tag of its image |
  | `🧹 lint / 🐍 python` | ruff's `rev` | `version` |

- **The same config files:**
  a hook's arguments name each file of its check that
  `.github/configs/` holds, and no other: `.gitleaks.toml`, `zizmor.yml`,
  `osv-scanner.toml`, `trivy.yaml` and `.trivyignore`, `actionlint.yaml`,
  `ruff.toml`.
- **The same excludes:**
  the args of the `lint-shell` and `test-shell` hooks are the globs of the
  pipelines' `shell-exclude` inputs, of the lint and the test job; the
  `--x-exclude=g:` args of the osv-scanner hook, those of
  `dependencies-exclude`. The hooks of `8bit-industries/actions` too.
- **The actions at `main`:**
  the `rev` of `8bit-industries/actions` is `main`'s commit. In the
  pipeline, that is the commit of the reusable workflow the job runs; on a
  machine, `git ls-remote` asks for it with the machine's own access.
- **The hooks of `8bit-industries/actions`**
  run the actions' own scripts, so their settings and versions are those
  of the actions by design: only their pin and excludes are checked.

> ℹ️ A newer release of a tool fails nothing: the actions move their pins,
> and the hooks follow.
