# 🕵️ detect-changes

Establishes precisely what a pull request or push changed, so that a
pipeline spends minutes only on work that is needed. On a pull request it
compares the branch with its base branch; on a push, with the branch as it
was before the push, regardless of the number of commits pushed. It then
answers one question: did any file under the given paths change? A manual
run always counts as changed, and so does a run with nothing to compare
with: a push whose previous tip is not in the clone, as after a force push,
or a first commit, which has no parent. The first push of a new branch is
compared with the commit before its last one.

> ⚠️ Requires a checkout with `fetch-depth: 2` on a pull request and
> `fetch-depth: 0` on a push.
> [job.detect-changes.yaml](../../workflows/README.md#️-jobdetect-changesyaml) provides both.

```yaml
- uses: 8bit-industries/actions/.github/actions/detect-changes@main
  id: changes
  with:
    # Required. Globs of the files that belong to the pipeline, one per line,
    # relative to the repository root.
    paths: |
      src/**
      .github/workflows/pipeline.domain.yaml
# Output: steps.changes.outputs.detected, 'true' or 'false'.
```

No configuration file.
