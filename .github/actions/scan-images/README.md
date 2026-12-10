# 🐳 scan-images

Inspects container images before they are released. It inventories every
package in each image and fails on high and critical vulnerabilities for
which a fix is available, so that every finding can be acted upon. The
images are supplied as one workflow artifact holding a `*.tar` per image,
each produced by `docker save -o <name>.tar <image>`.

Every image is scanned, in name order, against one update of the
vulnerability database, and reported on its own, so one failing image never
hides the findings of another.

> ⚠️ Fails when no image artifact is given.

> ⚠️ Fails when the artifact holds no `*.tar`.

```yaml
- uses: 8bit-industries/actions/.github/actions/scan-images@main
  with:
    # Required. Name of the artifact of this run that holds the images,
    # one *.tar each, such as mail.tar and mcp.tar, or image.tar alone.
    artifact: images
```

Configuration: `.github/configs/image-scanner.yaml`
([grype](https://oss.anchore.com/docs/reference/grype/configuration/)). The
default fails on high and critical vulnerabilities for which a fix is
available.

> ⚠️ Retain `fail-on-severity` in a replacement, or the scan never fails.

> ⚠️ Retain `only-fixed` in a replacement, or the scan also fails on
> vulnerabilities that have no fix yet.

## 💻 Before a commit

The `scan-images` hook runs the same scan on a workstation, so a vulnerable
package is found before the push rather than after it. A workstation has no
workflow artifact: the hook scans every `*.tar` in `.images`, a folder at
the root of the repository, which the
[build-images](../build-images/README.md) hook right before it builds:

```yaml
repos:
  - repo: https://github.com/8bit-industries/actions
    rev: <commit>
    hooks:
      - id: build-images
      - id: scan-images
```

> ⚠️ Fails when `.images` holds no `*.tar`, or is not there.

> ⚠️ Every `*.tar` in `.images` is scanned, one left by an earlier build
> included. `build-images` empties the folder first; a build of your own
> must too.

> ℹ️ Add `.images/` to the repository's `.gitignore`.

> ℹ️ The hook scans what the workstation built. Docker reuses its cached
> layers and base image there, so a finding may differ from the pipeline's
> fresh build until the image is rebuilt without the cache.

> ℹ️ Building and scanning take about two minutes, on every commit for now.
> The hook is meant for the push, and moves there once the hooks have a
> stage for it.

Any other folder is scanned from a clone of this repository, at the root of
the repository to check:

```bash
~/your-clone-of-this-repository/.github/scripts/run-action.sh scan-images --env IMAGES_DIR=<folder>
```
