# 🕵️ detect-changes

Tells a pipeline whether its paths changed, so the other jobs run only when
they did and a skipped job uses no runner. A pull request compares its merge
commit with the base branch's tip, a push with the branch's tip before the
push.

## 🚀 Usage

The first job of every pipeline:

```yaml
jobs:
  detect-changes:
    name: 🧰 your-component
    uses: 8bit-industries/actions/.github/workflows/job.detect-changes.yaml@main
    with:
      paths: |
        src/**
        .github/workflows/pipeline.your-component.yaml

  scan:
    needs: [detect-changes]
    if: needs.detect-changes.outputs.detected == 'true'
```

> ℹ️ Any other event, such as a manual or scheduled run or a new branch,
> counts as changed, and so does a commit with nothing to compare with.

## 🎛️ Inputs

- **`paths`**:
  the pipeline's paths, one git glob per line, relative to the root;
  `"**"` for the whole repository.

The output **`detected`** is `'true'` when a path changed, otherwise
`'false'`.
