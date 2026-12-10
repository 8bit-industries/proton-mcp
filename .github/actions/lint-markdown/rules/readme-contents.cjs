// @ts-check
// 8bit markdown style, rule 3: the repository's root README.md has an
// introduction under its H1, then "## 🧭 Contents" as its first H2, with a
// generated table of contents. The linter run with --fix writes the table.
// See src/docs/markdown-style.md in 8bit-industries/brand.
//
// Options, in the rule's entry of the markdownlint config:
//   heading  the text of the table's H2, its emoji included ("🧭 Contents")
//   guide    the page a finding links to

"use strict";

const path = require("node:path");
const { GUIDE, headingInfo, leadingEmoji, options, slug } = require("./shared.cjs");

const BLANK = new Set(["lineEnding", "lineEndingBlank", "whitespace"]);

/** True for README.md in the folder markdownlint-cli2 runs from. */
function isRootReadme(name) {
  return path.resolve(name) === path.resolve("README.md");
}

/** The text with every run of white space as one space. */
function spaced(text) {
  return text.replace(/\s+/gu, " ");
}

/** The heading's text for the table: no leading emoji, no link markup. */
function entryText(textToken) {
  return textToken.text
    .trim()
    .replace(leadingEmoji, "")
    .replace(/!?\[([^\]]*)\]\([^)]*\)/gu, "$1");
}

/** @type {import("markdownlint").Rule} */
const readmeContents = {
  names: ["8BIT003", "readme-contents"],
  description: "Root README.md has an introduction, then a table of contents",
  information: new URL("#-table-of-contents", GUIDE),
  tags: ["8bit", "headings", "links"],
  parser: "micromark",
  function: (params, onError) => {
    const { heading, guide } = options("8BIT003", params.config, {
      heading: "🧭 Contents",
      guide: new URL("#-table-of-contents", GUIDE),
    });
    if (!isRootReadme(params.name)) return;
    // The heading without its emoji, as the findings name it: "Contents".
    const name = heading.replace(leadingEmoji, "") || heading;
    const tokens = params.parsers.micromark.tokens;

    // Top-level headings in order, each with the anchor GitHub gives it.
    const seen = new Map();
    const headings = [];
    tokens.forEach((token, index) => {
      const info = headingInfo(token);
      if (!info || !info.textToken) return;
      const base = slug(info.textToken);
      const count = seen.get(base) || 0;
      seen.set(base, count + 1);
      headings.push({
        index,
        token,
        level: info.level,
        title: info.textToken.text.trim(),
        text: entryText(info.textToken),
        anchor: count ? `${base}-${count}` : base,
      });
    });

    const h1 = headings.find((h) => h.level === 1);
    const firstH2 = headings.find((h) => h.level === 2);
    const contents = headings.find(
      (h) => h.level === 2 && spaced(h.title) === spaced(heading)
    );
    if (!h1) return; // MD041 reports a missing H1.

    if (!contents) {
      onError({
        lineNumber: h1.token.startLine,
        detail: `Add "## ${heading}" after the introduction.`,
        information: guide,
      });
      return;
    }
    if (firstH2 !== contents) {
      onError({
        lineNumber: firstH2.token.startLine,
        detail: `"## ${heading}" must be the first H2.`,
        context: params.lines[firstH2.token.startLine - 1],
        information: guide,
      });
    }
    const intro = tokens
      .slice(h1.index + 1, contents.index)
      .some((t) => !BLANK.has(t.type) && !headingInfo(t));
    if (!intro) {
      onError({
        lineNumber: contents.token.startLine,
        detail: `Write an introduction under the H1, before ${name}.`,
        information: guide,
      });
    }

    // Every heading after the Contents section, nested by level. Subsections
    // of Contents itself, such as "🗂️ Repository layout", are left out.
    const after = headings.filter((h) => h.index > contents.index);
    const nextH2 = after.findIndex((h) => h.level <= 2);
    const expected = (nextH2 < 0 ? [] : after.slice(nextH2))
      .filter((h) => h.level >= 2)
      .map((h) => `${"  ".repeat(h.level - 2)}- [${h.text}](#${h.anchor})`);

    // The table is the first list after the heading, before any other heading.
    const end = after.length ? after[0].index : tokens.length;
    const list = tokens
      .slice(contents.index + 1, end)
      .find((t) => t.type === "listUnordered" || t.type === "listOrdered");

    if (!list) {
      if (!expected.length) return;
      const line = params.lines[contents.token.startLine - 1];
      onError({
        lineNumber: contents.token.startLine,
        detail: `${name} has no table. Run the linter with --fix to write it.`,
        information: guide,
        fixInfo: {
          editColumn: line.length + 1,
          insertText: `\n\n${expected.join("\n")}`,
        },
      });
      return;
    }

    let last = list.endLine;
    while (last > list.startLine && !params.lines[last - 1].trim()) last--;
    const actual = params.lines.slice(list.startLine - 1, last).map((l) => l.trimEnd());
    if (actual.join("\n") === expected.join("\n")) return;

    const detail = `${name} is out of date. Run the linter with --fix to regenerate it.`;
    onError({
      lineNumber: list.startLine,
      detail,
      information: guide,
      fixInfo: {
        editColumn: 1,
        deleteCount: params.lines[list.startLine - 1].length,
        insertText: expected.join("\n"),
      },
    });
    for (let n = list.startLine + 1; n <= last; n++) {
      onError({ lineNumber: n, detail, information: guide, fixInfo: { deleteCount: -1 } });
    }
  },
};

module.exports = readmeContents;
