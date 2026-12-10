# 🤖 lint-agents

Keeps the instructions every repository gives AI coding agents the same.
It holds the `AGENTS.md` at the root of the repository to a template: the
same headings in the same order, and the same text where every repository
says the same. A `CLAUDE.md` fails the lint wherever it is, because agents
read `AGENTS.md`, and one file keeps every agent on the same instructions.

> ℹ️ Reads the `AGENTS.md` at the root and every tracked `CLAUDE.md` of the
> repository, unless explicit paths are given, less the paths its exclusions
> leave out. An `AGENTS.md` deeper in the tree, such as one a framework
> writes, is not checked.

> ⚠️ Fails when there is no `AGENTS.md` at the root.

```yaml
- uses: 8bit-industries/actions/.github/actions/lint-agents@main
  with:
    # Optional. Directories or files to lint, one per line.
    # Default: the whole repository.
    paths: .
```

- **Configuration:**
  `.github/configs/agent-linter.md`
  is the template, written as below. A repository's own file replaces the
  default. The default is the same for a public and a private repository,
  and names no other repository, so a repository that runs copies of these
  actions gets it with them.
- **Exclusions:**
  `.github/configs/agent-linter.ignore`
  holds the paths that are not linted at all, one
  [git glob](https://git-scm.com/docs/gitglossary#Documentation/gitglossary.txt-glob)
  per line, where `*` stays within a directory and `**` crosses directories.
  It adds to the action's own list, which is empty.

> ℹ️ Which files are linted is never a parameter: the
> [check before a commit](../../../README.md#-before-a-commit) runs the lint
> with its defaults and reads the exclusions from the file too.

## 📐 The template

The template is an `AGENTS.md` with placeholders. The lint cuts both files
into sections, at every `#`, `##` and `###` heading outside a code block,
and compares them section by section:

- **Headings:**
  the file has the template's headings, in the same order and at the same
  level. A heading that ends in a space and `{{optional}}` may be left out.
- **Text:**
  each section has the template's text, where `{{name}}` stands for any
  text, none included, and every run of spaces and line breaks counts as
  one space. `{{repository}}` stands for the repository's name, taken from
  its `origin` remote.
- **Free sections:**
  a section whose text is one placeholder alone takes any text, deeper
  headings included.

HTML comments on lines of their own are left out of the template, so it can
explain itself:

```markdown
<!-- The template of our AGENTS.md. -->
# Agent instructions

`{{repository}}` {{what it does}}

## Workflow

Branch from `main` and open a pull request for every change.

## Rules {{optional}}

{{rules}}
```

That template takes this `AGENTS.md`, in a repository named `widgets`:

```markdown
# Agent instructions

`widgets` builds the widget catalogue.

## Workflow

Branch from `main` and open a pull request for every change.
```

The default template is the one of the maintainers' own repositories. It
names no other repository: a repository's own rules go in `AGENTS.md`, and
what every repository shares stays out of it. Names of other repositories,
in this file or any other, are the secret scan's to catch in a public
repository.

## 📋 The rules

| Rule | Checks |
|---|---|
| `AGENTS001` | The repository has an `AGENTS.md` at its root |
| `AGENTS002` | The repository has no `CLAUDE.md` |
| `AGENTS003` | The headings of `AGENTS.md` are the template's |
| `AGENTS004` | Each section of `AGENTS.md` has the template's text |

Each finding says where the file parts from the template: the heading it
expected, or the text, from the word where they differ.
