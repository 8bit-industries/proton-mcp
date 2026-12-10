# 📝 lint-markdown

Keeps the documentation people read consistent. It checks every markdown
file against the 8bit markdown style: an emoji on each main heading and
blockquote, a line before every section, a bold title on every list item,
and a generated table of contents in the repository's `README.md`, next to
the established rules for well-formed markdown. A repository can tune the
style, switch it off, or add rules of its own.

> ℹ️ Lints every tracked `.md` file of the repository unless explicit paths
> are given, less the paths its exclusions leave out.

> ⚠️ Fails when it finds no markdown file to lint.

```yaml
- uses: 8bit-industries/actions/.github/actions/lint-markdown@main
  with:
    # Optional. Directories or files to lint, one per line.
    # Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/markdown-linter.yaml`
  ([markdownlint](https://github.com/DavidAnson/markdownlint/blob/main/doc/Rules.md))
  switches individual rules on or off and sets their options, including
  those of the [8bit style's rules](#-the-8bit-styles-rules). A
  repository's own file replaces the default.
- **Rules of your own:**
  `.github/configs/markdown-linter/rules/`
  holds a repository's own rules, one `.cjs` file each, checked next to
  the 8bit style's. [Writing a rule](#-writing-a-rule) shows how.
- **Exclusions:**
  `.github/configs/markdown-linter.ignore`
  holds the paths that are not linted at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, below.

Markdown that is not written for readers is excluded by the action's own
list: instructions and context files for AI agents (`AGENTS.md`,
`CLAUDE.md`, `CONTEXT.md`, `CONTEXT-MAP.md`, `GLOSSARY.md`, `GLOSSARY-MAP.md`, `SKILL.md`,
`.github/copilot-instructions.md`, `.claude/`, `docs/agents/`, and the
templates of the agent linter, `.github/configs/agent-linter*.md`), decision records (`docs/adr/`), the issue and
pull request templates GitHub reads from `.github/`, and `CHANGELOG.md`,
`LICENSE.md`, `node_modules/` and `vendor/` at any depth.

> ⚠️ A repository's own markdownlint files (`.markdownlint-cli2.*`,
> `.markdownlint.*`) are read as well and take precedence. Remove them when
> adopting this lint.

> ℹ️ Which files are linted is never a parameter: the
> [check before a commit](../../../README.md#-before-a-commit) runs the lint
> with its defaults and reads the exclusions from the file too.

When the exclusions leave a file out, the heading says so, with the number
of tracked files left out and each pattern that matched one, the action's
own first:

```text
  info:
    config      .github/configs/markdown-linter.yaml    (org default)
    exclusions  .github/configs/markdown-linter.ignore  (added to the org default)
    ! skipped   9 files: **/AGENTS.md, docs/adr/**, docs/notes/**
```

## 🎨 The 8bit style's rules

The style's rules are on by default and tagged `8bit`. Each is set in
`.github/configs/markdown-linter.yaml` by its name or its alias.

| Rule | Alias | Checks | Options |
|---|---|---|---|
| `8BIT001` | `heading-emoji` | Every H1 and H2 starts with an emoji | `max_level`: the lowest heading level that needs one. Default: 2 |
| `8BIT002` | `blockquote-emoji` | Every blockquote starts with an emoji | |
| `8BIT003` | `readme-contents` | The root `README.md` has an introduction, then a generated table of contents as its first H2 | `heading`: the text of that H2. Default: `🧭 Contents` |
| `8BIT004` | `list-title` | Every list item opens with a bold title | |
| `8BIT005` | `list-title-line` | An item longer than one line puts its title alone on the first | `max_line`: the length of a line, indentation and marker included. Default: 80 |
| `8BIT006` | `section-divider` | A line of `---` comes before every H3 and lower unless it follows a heading, and before an H2 that follows subsections; a surplus one is flagged too | |

Every rule also takes `guide`: the page its findings link to. By default
it is the section of the 8bit markdown style that the rule checks.

```yaml
# List items may run to 100 characters before the title needs its own line.
8BIT005:
  max_line: 100
# The table of contents is headed "## 📑 Table of contents".
readme-contents:
  heading: 📑 Table of contents
```

A rule is switched off by its name or its alias, and all six by their tag:

```yaml
# Every rule of the 8bit style.
8bit: false
# Or one at a time.
8BIT003: false
list-title: false
```

> ⚠️ markdownlint reads the entries in order, and a later one wins. An entry
> for one of the style's rules below `8bit: false`, even one that only sets
> an option, switches that rule back on. Write `8bit: false` last to switch
> them all off.

> ℹ️ `8BIT005: true` keeps every default. An option the rule does not take,
> or a value of the wrong kind, fails the lint with a finding that names
> it.

## 🔧 Writing a rule

Every `.cjs` file directly in `.github/configs/markdown-linter/rules/` is
loaded as a
[markdownlint custom rule](https://github.com/DavidAnson/markdownlint/blob/main/doc/CustomRules.md),
next to the 8bit style's. A file exports one rule, or an array of them:

```js
// .github/configs/markdown-linter/rules/no-todo.cjs
"use strict";

module.exports = {
  // A unique name first, then an alias: either one sets the rule.
  names: ["EX001", "no-todo"],
  description: "No TODO is left in the text",
  // `example: false` switches off every rule tagged example.
  tags: ["example"],
  // "none" reads the lines; "micromark" also gives the parsed tokens.
  parser: "none",
  function: (params, onError) => {
    params.lines.forEach((line, index) => {
      if (line.includes("TODO")) {
        onError({ lineNumber: index + 1, detail: "Finish it.", context: line });
      }
    });
  },
};
```

- **Name it**
  with a prefix and number of your own, such as `EX001`, and a readable
  alias. `MD` belongs to markdownlint and `8BIT` to the 8bit style.
- **Switch it off**
  like any other rule, in `.github/configs/markdown-linter.yaml`:
  `EX001: false`, `no-todo: false` or `example: false`.
- **Options**
  come from the rule's entry there, as `params.config`: `EX001: { limit:
  3 }` gives `params.config.limit`. With `EX001: true`, or no entry,
  `params.config` is `{}`.
- **Built-in modules only:**
  nothing is installed for a rule, so it can `require` what Node.js
  provides and nothing else. A helper the rules share goes in a
  subdirectory, where it is not loaded as a rule.

> ℹ️ A repository's own rules run with `8bit: false` too: together, they
> replace the 8bit style with a style of your own.
