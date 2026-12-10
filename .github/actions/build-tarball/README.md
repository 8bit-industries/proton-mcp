# 📦 build-tarball

proton-mcp's own action: the assets of a release, from the commit checked
out, uploaded as an artifact that
[release-github](../release-github/README.md) publishes.

- **The tarball**
  `proton-mcp.tar.gz`: the tracked files under `proton-mcp/`, a `VERSION`
  file with the tag, and `FILES`, every file of the release, which
  `install.sh` reads to tell them from an installation's own.
- **Its checksum**
  `proton-mcp.tar.gz.sha256`, which `install.sh` checks before it unpacks
  anything.
- **The installer**
  `install.sh`, which `releases/latest/download/install.sh` serves.

The same commit gives the same bytes: owner, order and times are fixed.

> ℹ️ A small action of this repository's own: a script and an upload, with
> no heading or result box. Those come from the organisation's report
> script, a Copy here, which knows only the organisation's own actions.

## ⚙️ Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `version` | yes | | The version, SemVer without `v`, as the [version](../version/README.md) action gives it |
| `artifact` | no | `release-assets` | The name of the artifact the assets are uploaded as |

## 🚀 Usage

```yaml
build-tarball:
  name: 🔨 build / 📦 tarball
  needs: [detect-changes, version]
  if: needs.detect-changes.outputs.detected == 'true'
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      with:
        persist-credentials: false
    - uses: ./.github/actions/build-tarball
      with:
        version: ${{ needs.version.outputs.version }}
```

## 🧪 Tests

```bash
bats .github/actions/build-tarball/package.bats
```
