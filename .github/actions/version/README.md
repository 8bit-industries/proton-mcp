# 🔖 version

Gives every commit a version, worked out from the tags and the commit
messages since the last one: nothing to type and no file to bump. It
follows [Semantic Versioning](https://semver.org) and
[Conventional Commits](https://www.conventionalcommits.org): a breaking
change (`feat!:`) bumps the major, a `feat:` the minor and a `fix:` or
`perf:` the patch. `docs:`, `chore:` and the other types change nothing, so
they wait for the next release.

A commit of the main branch gets a plain version, such as `1.2.0`, any
other a prerelease, such as `1.2.0-pr.12.3` on pull request 12. The action
also says whether the version is one to release: a plain version with no
tag yet. Its tag is the version with a `v` before it.

> ℹ️ A history without a `feat:`, `fix:` or breaking commit yet is
> `0.0.0`, which is never released. The first `feat:` makes it `0.1.0`.

> ⚠️ Fails when the checkout is shallow: check out with `fetch-depth: 0`,
> so the history and the tags are there.

```yaml
version:
  name: 🏷️ version / 🔖 semver
  needs: [detect-changes]
  if: needs.detect-changes.outputs.detected == 'true'
  runs-on: ubuntu-latest
  outputs:
    version: ${{ steps.version.outputs.version }}
    tag: ${{ steps.version.outputs.tag }}
    release: ${{ steps.version.outputs.release }}
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      with:
        persist-credentials: false
        # The whole history and its tags: a version is worked out from them.
        fetch-depth: 0
    - id: version
      uses: 8bit-industries/actions/.github/actions/version@main
```

It takes no inputs, and gives three outputs:

| Output | What it holds |
|---|---|
| `version` | The version, such as `1.2.0` or `1.2.0-pr.12.3` |
| `tag` | Its tag, such as `v1.2.0` |
| `release` | `true` when the version is one to release, otherwise `false` |

A release job then runs only when there is one to make:

```yaml
if: github.ref == 'refs/heads/main' && needs.version.outputs.release == 'true'
```

- **Configuration:**
  `.github/configs/version-calculator.yaml`
  ([GitVersion](https://gitversion.net/docs/reference/configuration)) holds
  how the version is worked out. A repository's own file replaces the
  default whole, so start it from a copy.

The heading names the configuration, and the result box the version and
whether it is to be released:

```text
  info:
    config  .github/configs/version-calculator.yaml  (org default)
```
