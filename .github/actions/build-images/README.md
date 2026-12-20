# 🐳 build-images

**proton-mcp's own action: the container images, built for the image scan.**

Builds the images `.github/configs/image-builder.yaml` lists, each from its
own Dockerfile for the platform it runs on, saves each with `docker save`
to `<name>.tar`, and uploads every tar as one workflow artifact, which
[scan-images](../scan-images/README.md) scans. The images are built one
after the other, in the order the configuration lists them; the first that
fails stops the build.

> ⚠️ Fails when the repository has no `.github/configs/image-builder.yaml`,
> or it lists no images.

> ⚠️ Fails when an image has no name, context or tag, when its context
> holds no `Dockerfile`, or when two images share a name.

## 🧭 Contents

- [Usage](#-usage)
- [Configuration](#️-configuration)
- [Tests](#-tests)

## 🚀 Usage

```yaml
build:
  name: 🔨 build / 🐳 images
  runs-on: ubuntu-latest
  steps:
    - uses: $/.github/actions/checkout
    - uses: $/.github/actions/build-images
      with:
        # Optional. Name of the artifact the images are uploaded as, one
        # *.tar each. Default: images.
        artifact: images
```

The scan job then takes the same artifact, as `images: true` and
`image-artifact: images`, and lists the build in its `needs`.

> ℹ️ The job needs Docker, jq and yq, either flavour, which GitHub's hosted
> runners have.

## ⚙️ Configuration

The images live in `.github/configs/image-builder.yaml`: there is no
default.

```yaml
images:
  # Saved as mail.tar. The context is the folder with its Dockerfile.
  - name: mail
    context: src/mail
    tag: proton-mcp-mail:ci
  - name: mcp
    context: src/mcp
    tag: proton-mcp-server:ci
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

## 🧪 Tests

`prepare.bats` and `build.bats`, beside the scripts, run them against
fixtures with a stub for Docker; `🧪 test / 🐚 shell` runs them with every
other bats test.
