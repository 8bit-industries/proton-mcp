# 🐙 release-github

Publishes every file in a directory as a new GitHub Release at the commit
of the run. Its notes list the pull requests merged since the previous
release, the run that built it and each file's checksum. Given the name of
an artifact of the run, it first downloads that artifact's files into the
directory.

When it is done, whether the release was made or not, a result box in the
log and the run's summary page show the tag and how many files it holds,
with links to the release and its tag. The summary page also carries the
release notes.

> ⚠️ Fails when the tag already exists or GitHub cannot say whether it does,
> when the artifact does not exist, and when the directory holds no file.

```yaml
release:
  name: 🎁 release / 🐙 github
  needs: [detect-changes, security-gate, build]
  if: github.ref == 'refs/heads/main' && needs.detect-changes.outputs.detected == 'true'
  runs-on: ubuntu-latest
  timeout-minutes: 10
  permissions:
    contents: write # creates the release and its tag
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      with:
        persist-credentials: false
    - uses: 8bit-industries/actions/.github/actions/release-github@main
      with:
        # Optional. An artifact of the run whose files to download into the
        # directory and release. Default: none, the directory's files as they
        # are.
        artifact-name: ${{ needs.build.outputs.artifact-name }}
        # Required. The directory whose files become the release assets.
        directory: ${{ runner.temp }}/release-assets
        # Required. The tag to create.
        tag: v1.2.0
        # Optional. The release title. Default: the tag.
        title: ""
        # Optional. Marks the release as a prerelease. Default: false.
        prerelease: "false"
        # Optional. A token allowed contents: write. Default: the run's own.
        token: ${{ github.token }}
```

No configuration file.
