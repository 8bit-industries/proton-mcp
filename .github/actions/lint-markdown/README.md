# 📝 lint-markdown

Keeps the documentation people read consistent with the
[8bit markdown style](https://github.com/8bit-industries/brand/blob/main/src/docs/markdown-style.md)
and the established rules for well-formed markdown. Runs
[markdownlint-cli2](https://github.com/DavidAnson/markdownlint-cli2) 0.24.2
through the official
[markdownlint-cli2-action](https://github.com/DavidAnson/markdownlint-cli2-action),
with the style's own rules in
[`.github/configs/markdownlint/rules/`](../../configs/markdownlint/rules), on every `*.md` and
`*.markdown` file.

## 🚀 Usage

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
```

## 🎛️ Inputs

- **`markdown`**: runs the lint; on by default.

## 📏 The style's rules

| Rule | What it wants |
|---|---|
| `8BIT001` heading-emoji | Every H1 and H2 starts with an emoji |
| `8BIT002` blockquote-emoji | Every blockquote starts with an emoji |
| `8BIT003` readme-contents | The root `README.md` has an introduction, then `## 🧭 Contents` |
| `8BIT004` list-title | Every list item opens with a bold title |
| `8BIT005` list-title-line | A list item longer than 80 characters puts its title on its own line |
| `8BIT006` section-divider | A `---` line before every H3 and lower |

## ⚙️ Configuration

- **Config**
  [`8bit.markdownlint-cli2.yaml`](../../configs/markdownlint/8bit.markdownlint-cli2.yaml), the style,
  is always the base. `.github/configs/.markdownlint-cli2.yaml`, from
  [`template.markdownlint-cli2.yaml`](template.markdownlint-cli2.yaml), is
  read on top of it: a rule it sets wins, `8bit: false` switches the
  style's rules off.
- **Leave a path out**
  with `ignores` in that file. Agent files, decision records and what git
  ignores are left out already.
- **Silence one finding**
  with `<!-- markdownlint-disable-next-line MD033 -->` above its line.

> ⚠️ A repository's `ignores` replaces the style's list instead of adding
> to it. The template starts as a copy of it.

> ⚠️ Fails when the repository has a `.markdownlint-cli2.yaml` at its root
> as well: the action puts the one of `.github/configs/` there.
