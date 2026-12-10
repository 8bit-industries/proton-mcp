// @ts-check
// 8bit markdown style, rule 6: a horizontal line (---) comes before every H3
// and lower, unless the heading follows another heading directly. GitHub
// already draws a line under every H1 and H2, so they get none, except an H2
// after subsections: there the line closes the group of subsections above.
// The linter run with --fix adds a missing line and removes a surplus one.
// See src/docs/markdown-style.md in 8bit-industries/brand.
//
// Options, in the rule's entry of the markdownlint config:
//   guide  the page a finding links to

"use strict";

const { GUIDE, headingInfo, options } = require("./shared.cjs");

const BLANK = new Set(["lineEnding", "lineEndingBlank", "whitespace"]);

/** Index of the nearest token before `index` that is not blank, or -1. */
function previous(tokens, index) {
  let before = index - 1;
  while (before >= 0 && BLANK.has(tokens[before].type)) before--;
  return before;
}

/** @type {import("markdownlint").Rule} */
const sectionDivider = {
  names: ["8BIT006", "section-divider"],
  description:
    "A horizontal line comes before every H3 and lower unless it follows a heading, and before an H2 that follows subsections",
  information: new URL("#️-headings", GUIDE),
  tags: ["8bit", "headings", "hr"],
  parser: "micromark",
  function: (params, onError) => {
    const { guide } = options("8BIT006", params.config, {
      guide: new URL("#️-headings", GUIDE),
    });
    // Top-level tokens only: a heading inside a list or quote is not a section.
    const tokens = params.parsers.micromark.tokens;
    let lastLevel = 0;
    tokens.forEach((token, index) => {
      const heading = headingInfo(token);
      if (!heading) return;
      const afterSubsections = lastLevel >= 3;
      lastLevel = heading.level;
      const before = previous(tokens, index);
      const line = before >= 0 && tokens[before].type === "thematicBreak" ? tokens[before] : null;
      const anchor = before >= 0 ? (line ? previous(tokens, before) : before) : -1;
      const afterHeading = anchor >= 0 && headingInfo(tokens[anchor]) !== null;
      const wanted =
        (heading.level >= 3 && !afterHeading) || (heading.level === 2 && afterSubsections);
      if (wanted && !line) {
        onError({
          lineNumber: token.startLine,
          detail: `Put a line of "---" before the H${heading.level}, with a blank line on each side.`,
          context: params.lines[token.startLine - 1],
          information: guide,
          fixInfo: { editColumn: 1, insertText: "---\n\n" },
        });
      } else if (!wanted && line) {
        const reason =
          heading.level >= 3
            ? "it directly follows a heading"
            : `GitHub already draws a line under an H${heading.level}, and no subsections come before it`;
        // Remove the line and the blank line after it, so one blank line remains.
        const blankAfter = params.lines[line.startLine]?.trim() === "";
        onError({
          lineNumber: line.startLine,
          detail: `Remove the "---" before the H${heading.level}: ${reason}.`,
          context: params.lines[token.startLine - 1],
          information: guide,
          fixInfo: { deleteCount: -1 },
        });
        if (blankAfter) {
          onError({
            lineNumber: line.startLine + 1,
            detail: `Remove the blank line left by the "---" before the H${heading.level}.`,
            context: params.lines[token.startLine - 1],
            information: guide,
            fixInfo: { deleteCount: -1 },
          });
        }
      }
    });
  },
};

module.exports = sectionDivider;
