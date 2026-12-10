# 🐳 build-images

Builds a repository's container images the same way in the pipeline and on
a workstation, ready for [scan-images](../scan-images/README.md). Each image
is built from its own Dockerfile for the platform it runs on, saved with
`docker save` to `<name>.tar`, and every tar is uploaded as one workflow
artifact.

The images are built one after the other, in the order the configuration
lists them; the first that fails stops the build.

> ⚠️ Fails when the repository has no `.github/configs/image-builder.yaml`,
> or it lists no images.

> ⚠️ Fails when an image has no name, context or tag, when its context
> holds no `Dockerfile`, or when two images share a name.

```yaml
build:
  name: 🔨 build / 🐳 images
  runs-on: ubuntu-latest
  steps:
    - uses: actions/checkout@<commit> # v7
      with:
        persist-credentials: false
    - uses: 8bit-industries/actions/.github/actions/build-images@main
      with:
        # Optional. Name of the artifact the images are uploaded as, one
        # *.tar each. Default: images.
        artifact: images
```

The scan job then takes the same artifact, as `image-artifact: images`, and
lists the build in its `needs`.

## ⚙️ Configuration

The images live in `.github/configs/image-builder.yaml`, which every
repository writes itself: there is no default.

```yaml
images:
  # Saved as mail.tar. The context is the folder with its Dockerfile.
  - name: mail
    context: src/mail
    tag: your-repository-mail:ci
  - name: server
    context: src/server
    tag: your-repository-server:ci
    # Optional. Default: linux/amd64.
    platform: linux/arm64
```

| Key | Required | What it is |
| --- | --- | --- |
| `name` | Yes | The tar's name, `<name>.tar`: lower case, digits, dots, dashes and underscores |
| `context` | Yes | A folder of the repository holding a `Dockerfile`, the build's context |
| `tag` | Yes | The image's name and tag, as `docker save` stores it |
| `platform` | No | The `os/arch` to build for, `linux/amd64` by default |

> ℹ️ Every mistake in the file is reported at once, each with its image,
> before anything is built.

## 💻 Before a commit

The `build-images` hook builds the same images on a workstation, and
`scan-images` right after it scans them, so a vulnerable package is found
before the push rather than after it. A workstation has no workflow
artifact: the images go to `.images`, a folder at the root of the
repository, which the build empties first.

```yaml
repos:
  - repo: https://github.com/8bit-industries/actions
    rev: <commit>
    hooks:
      - id: build-images
      - id: scan-images
```

> ⚠️ List `build-images` right before `scan-images`, or the scan reads an
> earlier build.

> ℹ️ Add `.images/` to the repository's `.gitignore`.

> ℹ️ Building and scanning take about two minutes, on every commit for now.
> The hooks are meant for the push, and move there once the hooks have a
> stage for it.

Any other folder is built into from a clone of this repository, at the root
of the repository to build:

```bash
~/your-clone-of-this-repository/.github/scripts/run-action.sh build-images --env IMAGES_DIR=<folder>
```
