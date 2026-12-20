# 🔖 version

Gives every commit a version, worked out from the tags and the commit
messages since the last one: nothing to type and no file to bump. It
follows [Semantic Versioning](https://semver.org) and
[Conventional Commits](https://www.conventionalcommits.org), and says
whether the version is one to release. Runs
[GitVersion](https://gitversion.net) 7.0.1 through the official
[GitTools actions](https://github.com/GitTools/actions).

## 🚀 Usage

```yaml
jobs:
  version:
    name: 🏷️ version / 🔖 semver
    runs-on: ubuntu-latest
    permissions:
      contents: read
    outputs:
      version: ${{ steps.version.outputs.version }}
      tag: ${{ steps.version.outputs.tag }}
      release: ${{ steps.version.outputs.release }}
    steps:
      - uses: 8bit-industries/actions/.github/actions/checkout@main
        with:
          fetch-depth: 0 # the whole history and its tags
      - id: version
        uses: 8bit-industries/actions/.github/actions/version@main
```

A release job then runs only when there is one to make:

```yaml
if: github.ref == 'refs/heads/main' && needs.version.outputs.release == 'true'
```

> ⚠️ Fails when the checkout is shallow: check out with `fetch-depth: 0`, so
> the history and the tags are there.

> ℹ️ A history without a `feat:`, `fix:`, `perf:` or breaking commit yet is
> `0.0.0`, which is never released.

## 🎛️ Inputs

None.

## 📤 Outputs

- **`version`**: the version, such as `1.2.0` or `1.2.0-pr.12.3`.
- **`tag`**: its tag, `v` and the version, such as `v1.2.0`.
- **`release`**
  `true` when the version is one to release: no prerelease, not `0.0.0`,
  and no tag of it yet; otherwise `false`.

## ⚙️ Configuration

- **Config**
  `.github/configs/GitVersion.yml`, from
  [`template.GitVersion.yml`](template.GitVersion.yml). Without it, the
  default beside the action is used. A repository's own file replaces the
  default whole, so start it from a copy.
- **The default**
  bumps the major on a breaking change (`feat!:`, `BREAKING CHANGE:`), the
  minor on a `feat:` and the patch on a `fix:` or `perf:`. Every other type
  bumps nothing, and waits for the next release.
- **On `main`**
  a commit gets a plain version, such as `1.2.0`. On a pull request it gets
  a prerelease, such as `1.2.0-pr.12.3` on pull request 12.
