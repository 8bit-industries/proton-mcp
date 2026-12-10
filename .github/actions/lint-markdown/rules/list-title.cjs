// @ts-check
// 8bit markdown style, rules 4 and 5: every list item opens with a bold
// title, such as "- **Skipped** is acceptable when ...", after an optional
// emoji; an item that is only a link needs none. An item that doesn't fit
// on one line puts its title alone on the first line and starts its text on
// the next. See src/docs/markdown-style.md in 8bit-industries/brand.
//
// Options, in the rule's entry of the markdownlint config:
//   max_line  8BIT005: the longest line an item may fit on, in characters,
//             indentation and marker included (80)
//   guide     both: the page a finding links to

"use strict";

const { GUIDE, leadingEmoji, options, walk } = require("./shared.cjs");

const LISTS = new Set(["listUnordered", "listOrdered"]);
// Bold first, after an optional task box or emoji: "- [x] **Title** ...".
const TITLED = /^(?:\[[ xX]\]\s+)?(?:\*\*|__)\S/u;
// What may precede the title: one emoji, then a task box.
const TITLE_START = new RegExp(
  `^(?:${leadingEmoji.source.slice(1)})?(?:\\[[ xX]\\]\\s+)?`,
  "u"
);

function isLinkOnly(paragraph) {
  const parts = paragraph.children.filter(
    (t) => !(t.type === "data" && !t.text.trim())
  );
  return parts.length > 0 && parts.every((t) => t.type === "link");
}

/** Yields the first paragraph of each list item, when it opens the item. */
function* itemParagraphs(tokens) {
  for (const list of walk(tokens)) {
    if (!LISTS.has(list.type)) continue;
    for (let i = 0; i < list.children.length; i++) {
      if (list.children[i].type !== "listItemPrefix") continue;
      const content = list.children[i + 1];
      if (!content || content.type !== "content") continue;
      const paragraph = content.children[0];
      if (paragraph && paragraph.type === "paragraph") yield paragraph;
    }
  }
}

/** The length of the title prefix on the item's first line, or -1. */
function titleLength(text) {
  let at = text.match(TITLE_START)[0].length;
  const mark = text.slice(at, at + 2);
  if (mark !== "**" && mark !== "__") return -1;
  const close = text.indexOf(mark, at + 2);
  if (close < 0) return -1;
  at = close + 2;
  // An optional parenthesis right after the title, links inside it included.
  const gap = text.slice(at).match(/^\s*/u)[0].length;
  if (text[at + gap] === "(") {
    let depth = 0;
    for (let j = at + gap; j < text.length; j++) {
      if (text[j] === "(") depth++;
      else if (text[j] === ")" && --depth === 0) {
        at = j + 1;
        break;
      }
    }
  }
  // Punctuation that closes the title stays with it.
  while (/[:;,.!?]/u.test(text[at] || "")) at++;
  return at;
}

/** @type {import("markdownlint").Rule} */
const listTitle = {
  names: ["8BIT004", "list-title"],
  description: "List items open with a bold title",
  information: new URL("#-lists", GUIDE),
  tags: ["8bit", "bullet", "ol", "ul"],
  parser: "micromark",
  function: (params, onError) => {
    const { guide } = options("8BIT004", params.config, {
      guide: new URL("#-lists", GUIDE),
    });
    for (const paragraph of itemParagraphs(params.parsers.micromark.tokens)) {
      const text = paragraph.text.replace(leadingEmoji, "");
      if (TITLED.test(text) || isLinkOnly(paragraph)) continue;
      onError({
        lineNumber: paragraph.startLine,
        detail: 'Open the item with a bold title: "- **Title** text".',
        context: params.lines[paragraph.startLine - 1],
        information: guide,
      });
    }
  },
};

/** @type {import("markdownlint").Rule} */
const listTitleLine = {
  names: ["8BIT005", "list-title-line"],
  description: "A list item too long for one line puts its title on a line of its own",
  information: new URL("#-lists", GUIDE),
  tags: ["8bit", "bullet", "ol", "ul"],
  parser: "micromark",
  function: (params, onError) => {
    const { max_line, guide } = options("8BIT005", params.config, {
      max_line: 80,
      guide: new URL("#-lists", GUIDE),
    });
    for (const paragraph of itemParagraphs(params.parsers.micromark.tokens)) {
      const line = params.lines[paragraph.startLine - 1];
      const fits =
        paragraph.startLine === paragraph.endLine && [...line].length <= max_line;
      if (fits) continue;
      const first = line.slice(paragraph.startColumn - 1);
      const title = titleLength(first);
      if (title < 0) continue; // 8BIT004 reports an item without a title.
      const gap = first.slice(title).match(/^\s*/u)[0].length;
      if (title + gap >= first.length) continue;
      const indent = line.slice(0, paragraph.startColumn - 1).replace(/[^>\s]/gu, " ");
      onError({
        lineNumber: paragraph.startLine,
        detail: `Longer than one line of ${max_line}: put the title alone on the first line.`,
        context: line,
        information: guide,
        fixInfo: {
          editColumn: paragraph.startColumn + title,
          deleteCount: gap,
          insertText: `\n${indent}`,
        },
      });
    }
  },
};

module.exports = [listTitle, listTitleLine];
