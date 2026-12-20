# 📥 checkout

Checks out the repository with
[actions/checkout](https://github.com/actions/checkout), pinned at a commit,
without keeping the job's token in `.git/config`, so a later step can't push
with it or read it.

## 🚀 Usage

```yaml
steps:
  - uses: 8bit-industries/actions/.github/actions/checkout@main
    with:
      fetch-depth: 0 # the whole history, as a secret scan needs
```

## 🎛️ Inputs

- **`fetch-depth`**: commits to fetch, `1` by default; `0` fetches them all.
