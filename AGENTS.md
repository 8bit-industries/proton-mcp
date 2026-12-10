# Local instructions

`proton-mcp` gives AI agents access to Proton through an MCP server and containers: Mail through Proton Bridge first, Calendar and Drive later. Every message an agent sends is checked against a sender × recipient authorization matrix. Part of the `proton-mcp` Project.

## Domain docs

No CONTEXT.md yet: `/domain-modeling` writes it when a term needs pinning down.

## Rules

- **Public**: this repository is public. Name no private repository of the organisation in any file or commit message, not even as a bare name: refer to one by what it is, such as "the organisation's infrastructure repository". The secret scan checks it with the public config, `.github/configs/secret-scanner.toml`.
- **Copies**: `.github/workflows/job.*.yaml`, `.github/actions/` but `build-tarball`, `.github/scripts/`, and the configs that open with `# Copy of the 8bit-industries` are Copies of the organisation's actions. Never edit one: change the source there and copy again.
- **Releases**: the Pipeline releases from `main`, as `v<semver>`, when a `feat`, `fix`, `perf` or breaking commit has landed since the last tag; every other type waits for the next. The commit type of a squash merge, the pull request's title, decides the version.
- **Secrets**: no credential, token or Proton address of ours in the repository, a test fixture or a CI log. Examples use `example.com`.
- **Runtime logs**: proton-mcp is our own MCP server on our own infrastructure, so its runtime logs may hold our addresses, but never a recipient, subject or body of a message. The audit line identifies a message by its Message-ID only.
