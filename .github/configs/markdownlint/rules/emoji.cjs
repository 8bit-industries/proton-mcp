// @ts-check
// 8bit markdown style, rules 1 and 2: H1 and H2 headings and blockquotes
// start with an emoji. See src/docs/markdown-style.md in 8bit-industries/brand.
//
// Options, in the rule's entry of the markdownlint config:
//   max_level  8BIT001: the lowest heading level that needs one (2: H1 and H2)
//   guide      both: the page a finding links to

"use strict";

const { GUIDE, headingInfo, options, startsWithEmoji, walk } = require("./shared.cjs");

// Tokens inside a blockquote that hold no content of their own.
const QUOTE_MARKUP = new Set([
  "blockQuotePrefix",
  "blockQuoteMarker",
  "blockQuotePrefixWhitespace",
  "linePrefix",
  "lineEnding",
  "lineEndingBlank",
  "whitespace",
]);

/** @type {import("markdownlint").Rule} */
const headingEmoji = {
  names: ["8BIT001", "heading-emoji"],
  description: "Main headings start with an emoji",
  information: new URL("#\uFE0F-headings", GUIDE),
  tags: ["8bit", "headings"],
  parser: "micromark",
  function: (params, onError) => {
    const { max_level, guide } = options("8BIT001", params.config, {
      max_level: 2,
      guide: new URL("#\uFE0F-headings", GUIDE),
    });
    for (const token of walk(params.parsers.micromark.tokens)) {
      const heading = headingInfo(token);
      if (!heading || heading.level > max_level) continue;
      const text = heading.textToken ? heading.textToken.text.trim() : "";
      if (!startsWithEmoji.test(text)) {
        onError({
          lineNumber: token.startLine,
          detail: `Start the H${heading.level} with an emoji.`,
          context: params.lines[token.startLine - 1],
          information: guide,
        });
      }
    }
  },
};

/** @type {import("markdownlint").Rule} */
const blockquoteEmoji = {
  names: ["8BIT002", "blockquote-emoji"],
  description: "Blockquotes start with an emoji",
  information: new URL("#-blockquotes", GUIDE),
  tags: ["8bit", "blockquote"],
  parser: "micromark",
  function: (params, onError) => {
    const { guide } = options("8BIT002", params.config, {
      guide: new URL("#-blockquotes", GUIDE),
    });
    for (const token of walk(params.parsers.micromark.tokens)) {
      if (token.type !== "blockQuote") continue;
      const first = token.children.find((t) => !QUOTE_MARKUP.has(t.type));
      // A quote that only holds another quote is checked through that one.
      if (!first || first.type === "blockQuote") continue;
      if (!startsWithEmoji.test(first.text.trimStart())) {
        onError({
          lineNumber: first.startLine,
          detail: "Start the blockquote with an emoji: ✅ ⚠️ ℹ️ ❌ ❓ ❗ or another.",
          context: params.lines[first.startLine - 1],
          information: guide,
        });
      }
    }
  },
};

module.exports = [headingEmoji, blockquoteEmoji];
