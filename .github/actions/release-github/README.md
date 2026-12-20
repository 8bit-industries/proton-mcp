# 🐙 release-github

Publishes the files of a directory as a new GitHub Release at the commit of
the run, with the notes GitHub generates from the pull requests merged
since the previous release. Given an artifact of the run, it first
downloads its files into the directory with the official
[download-artifact](https://github.com/actions/download-artifact). Creates
the release with the [GitHub CLI](https://cli.github.com),
`gh release create`.

## 🚀 Usage

```yaml
jobs:
  release:
    name: 🎁 release / 🐙 github
    needs: [version, build]
    if: github.ref == 'refs/heads/main' && needs.version.outputs.release == 'true'
    runs-on: ubuntu-latest
    permissions:
      contents: write # creates the release and its tag
    steps:
      - uses: 8bit-industries/actions/.github/actions/checkout@main
      - uses: 8bit-industries/actions/.github/actions/release-github@main
        with:
          artifact-name: ${{ needs.build.outputs.artifact-name }}
          directory: release-assets
          tag: ${{ needs.version.outputs.tag }}
```

> ⚠️ Fails when the directory holds no file. Subdirectories are left out.

> ⚠️ Fails when the tag exists already, with or without a release.

> ⚠️ Fails when `artifact-name` names no artifact of the run.

> ⚠️ Fails when the token may not write the repository's contents.

## 🎛️ Inputs

- **`artifact-name`**
  an artifact of the run whose files to download into `directory`; none by
  default, which releases what `directory` holds already.
- **`directory`**
  (required): the directory whose files become the release's assets,
  relative to the workspace.
- **`tag`**
  (required): the tag of the release, created at the commit of the run.
- **`title`**: the release's title; the tag by default.
- **`prerelease`**: `true` marks it as a prerelease; `false` by default.
- **`token`**: the token that creates the release; the run's own by default.
