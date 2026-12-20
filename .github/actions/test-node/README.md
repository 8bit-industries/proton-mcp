# 🟢 test-node

Proves a Node workspace works, not only that it builds. It runs the
`typecheck`, `lint` and `test` scripts of the root `package.json`, those it
has, in that order, after a frozen install. All of them run, even after one
fails, so one run shows everything that is wrong. Installs
[pnpm](https://pnpm.io) with the official
[action-setup](https://github.com/pnpm/action-setup), at the version
`packageManager` names, and Node with the official
[setup-node](https://github.com/actions/setup-node), with pnpm's store
cached.

## 🚀 Usage

Through the test reusable workflow, which runs it when switched on:

```yaml
jobs:
  test:
    name: 🧪 test
    needs: [detect-changes]
    if: needs.detect-changes.outputs.detected == 'true'
    uses: 8bit-industries/actions/.github/workflows/job.test.yaml@main
    with:
      node: true
      node-version: "26"
```

> ⚠️ Fails when the root `package.json` names no pnpm version in
> `packageManager`.

> ⚠️ Fails when there is no `pnpm-lock.yaml` at the root, or when it does
> not match the `package.json` files: the install takes it as it is.

> ⚠️ Fails when the root `package.json` has none of the `typecheck`, `lint`
> and `test` scripts.

> ℹ️ Where a tracked `package.json` depends on `playwright` or
> `@playwright/test`, its Playwright installs Chromium and the system
> libraries it needs, so browser tests run headless.

## 🎛️ Inputs

- **`node`**: runs the tests; off by default.
- **`node-version`**: the Node version to run with; `26` by default.

## ⚙️ Configuration

- **Config:** none; the checks are the workspace's own scripts.
- **Test the packages**
  from the root scripts, such as `pnpm -r test`.
