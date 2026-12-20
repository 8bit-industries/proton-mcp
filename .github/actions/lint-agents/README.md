# 🤖 lint-agents

Keeps the instructions every repository gives its coding agents the same.
It holds the `AGENTS.md` at the root of the repository to a template: the
same headings in the same order, and the same text where every repository
says the same. A `CLAUDE.md` fails the lint, as agents read `AGENTS.md`.
Runs [`lint.sh`](lint.sh), which matches the file to the template with
the POSIX awk script [`match.awk`](match.awk).

## 🚀 Usage

Through the lint reusable workflow, which runs it unless switched off:

```yaml
jobs:
  lint:
    name: 🧹 lint
    uses: 8bit-industries/actions/.github/workflows/job.lint.yaml@main
    with:
      agents: true
```

> ⚠️ Fails when there is no `AGENTS.md` at the root of the repository.

> ⚠️ Fails on every `CLAUDE.md` tracked by git, wherever it is.

> ⚠️ Fails when the template is missing or empty.

> ℹ️ Only the `AGENTS.md` at the root is checked. One deeper in the tree,
> such as one a framework writes, is not.

## 🎛️ Inputs

- **`agents`**: runs the lint; on by default.

## ⚙️ Configuration

- **Template**
  `.github/configs/agent-linter.md`, from
  [`template.agent-linter.md`](template.agent-linter.md). Without it, the
  default beside the action is used. A repository's own file replaces the
  default whole.

## 📐 The template

The template is an `AGENTS.md` with placeholders. The lint cuts both files
into sections at every `#`, `##` and `###` heading outside a code block, and
compares them section by section:

- **Headings**
  are the template's, in the same order and at the same level. A heading
  that ends in a space and `{{optional}}` may be left out.
- **Text**
  is the template's, where `{{name}}` stands for any text, none included,
  and every run of spaces and line breaks counts as one space.
  `{{repository}}` stands for the repository's name.
- **Free sections**
  have one placeholder alone as their text. They take any text, deeper
  headings included.

HTML comments on lines of their own and a front matter are left out of the
template, so it can explain itself:

```markdown
<!-- The template of our AGENTS.md. -->
# Agent instructions

`{{repository}}` {{what it does}}

## Workflow

Branch from `main` and open a pull request for every change.

## Rules {{optional}}

{{rules}}
```

In a repository named `widgets`, that template takes this `AGENTS.md`:

```markdown
# Agent instructions

`widgets` builds the widget catalogue.

## Workflow

Branch from `main` and open a pull request for every change.
```

## 📋 The rules

| Rule | Checks |
|---|---|
| `AGENTS001` | The repository has an `AGENTS.md` at its root |
| `AGENTS002` | The repository tracks no `CLAUDE.md` |
| `AGENTS003` | The headings of `AGENTS.md` are the template's |
| `AGENTS004` | Each section of `AGENTS.md` has the template's text |

Each finding is an error at its line: the heading the lint expected, or the
text, from the word where the file parts from the template.
