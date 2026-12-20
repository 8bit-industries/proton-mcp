# 🐳 scan-images

Finds known vulnerabilities in container images before they ship: every
image of one artifact. Runs [grype](https://github.com/anchore/grype)
0.124.0, installed by the official
[scan-action](https://github.com/anchore/scan-action)'s `download-grype`.

## 🚀 Usage

Each image is a `*.tar` from `docker save`, all in one artifact uploaded
by an earlier job of the run:

```yaml
jobs:
  scan:
    name: 🛡️ scan
    needs: [build]
    permissions:
      contents: read
      pull-requests: read # gitleaks lists the commits of a pull request
    uses: 8bit-industries/actions/.github/workflows/job.scan.yaml@main
    secrets:
      GITLEAKS_LICENSE: ${{ secrets.GITLEAKS_LICENSE }}
    with:
      images: true
      image-artifact: images
```

> ⚠️ Fails when an image has a finding of medium severity or higher. Every
> other image is still scanned, and each failing one is named.

> ⚠️ Fails when the artifact holds no `*.tar`.

## 🎛️ Inputs

- **`images`**: runs the scan; off by default.
- **`image-artifact`**
  (`artifact` on the action): the artifact that holds the images; required.

## ⚙️ Configuration

- **Config**
  `.github/configs/.grype.yaml`, from
  [`template.grype.yaml`](template.grype.yaml). Its `fail-on-severity` is
  not read: the scan always fails on medium and above.
- **Leave a path out**
  with `exclude` in the config: paths inside the image.
- **Silence one finding**
  with an `ignore` entry in the config, with its reason.
