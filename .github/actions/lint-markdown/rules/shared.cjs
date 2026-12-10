// @ts-check
// Helpers shared by the 8bit markdown rules. No dependencies, so the rules
// run the same on a machine and on a runner.

"use strict";

// The 8bit markdown style guide, which a finding links to unless the rule's
// guide option names another page.
const GUIDE = "https://github.com/8bit-industries/brand/blob/main/src/docs/markdown-style.md";

/**
 * The rule's options: each of the defaults, unless the rule's entry in the
 * markdownlint config sets it, as in `8BIT005: { max_line: 100 }`.
 * markdownlint hands a rule its entry as params.config, {} for `true` or no
 * entry. A number must be a whole number above 0, a URL a valid URL, any
 * other option a text that is not blank. An option the rule does not take,
 * or a value of the wrong kind, throws: markdownlint reports the error as a
 * finding of the rule on line 1 of each file, so the lint fails and says why.
 *
 * @param {string} rule The rule's name, for the error.
 * @param {unknown} config The rule's params.config.
 * @param {Record<string, number | string | URL>} defaults Every option it takes.
 */
function options(rule, config, defaults) {
  const result = { ...defaults };
  const given = config && typeof config === "object" ? config : {};
  for (const [key, value] of Object.entries(given)) {
    if (!Object.hasOwn(defaults, key)) {
      const known = Object.keys(defaults).join(", ");
      throw new Error(`${rule}: no option "${key}". It takes ${known}.`);
    }
    const fallback = defaults[key];
    if (typeof fallback === "number") {
      if (!Number.isInteger(value) || value < 1) {
        throw new Error(`${rule}: ${key} is a whole number above 0, not ${JSON.stringify(value)}.`);
      }
      result[key] = value;
    } else if (fallback instanceof URL) {
      if (typeof value !== "string" || !URL.canParse(value)) {
        throw new Error(`${rule}: ${key} is a URL, not ${JSON.stringify(value)}.`);
      }
      result[key] = new URL(value);
    } else {
      if (typeof value !== "string" || !value.trim()) {
        throw new Error(`${rule}: ${key} is a text, not ${JSON.stringify(value)}.`);
      }
      result[key] = value.trim();
    }
  }
  return result;
}

// One emoji: a flag, a keycap, or a pictograph with an optional variation
// selector or skin tone, joined into a sequence with zero-width joiners.
const EMOJI =
  "(?:\\p{Regional_Indicator}{2}" +
  "|[#*0-9]\\uFE0F?\\u20E3" +
  "|\\p{Extended_Pictographic}[\\uFE0F\\p{Emoji_Modifier}]?" +
  "(?:\\u200D\\p{Extended_Pictographic}[\\uFE0F\\p{Emoji_Modifier}]?)*)";

const startsWithEmoji = new RegExp(`^${EMOJI}`, "u");
const leadingEmoji = new RegExp(`^${EMOJI}\\s*`, "u");

/** Yields every token in the tree, depth first, in document order. */
function* walk(tokens) {
  for (const token of tokens) {
    yield token;
    yield* walk(token.children);
  }
}

/** The heading's level and its text token, or null for a non-heading. */
function headingInfo(token) {
  if (token.type === "atxHeading") {
    const sequence = token.children.find((t) => t.type === "atxHeadingSequence");
    const text = token.children.find((t) => t.type === "atxHeadingText");
    return { level: sequence ? sequence.text.length : 1, textToken: text };
  }
  if (token.type === "setextHeading") {
    const line = token.children.find((t) => t.type === "setextHeadingLine");
    const text = token.children.find((t) => t.type === "setextHeadingText");
    return { level: line && line.text.trim().startsWith("=") ? 1 : 2, textToken: text };
  }
  return null;
}

// The anchor GitHub gives a heading, as markdownlint's MD051 computes it:
// the rendered text, lower-cased, keeping only letters, marks, numbers,
// underscores, hyphens and spaces, with spaces turned into hyphens.
const SLUG_TEXT = new Set(["characterEscapeValue", "codeTextData", "data", "mathTextData"]);
const SLUG_SKIP = new Set(["image", "reference", "resource"]);

function renderedText(tokens) {
  let text = "";
  for (const token of tokens) {
    if (SLUG_SKIP.has(token.type)) continue;
    if (SLUG_TEXT.has(token.type)) text += token.text;
    else text += renderedText(token.children);
  }
  return text;
}

function slug(textToken) {
  return renderedText(textToken ? textToken.children : [])
    .toLowerCase()
    .replace(/[^\p{Letter}\p{Mark}\p{Number}\p{Connector_Punctuation}\- ]/gu, "")
    .replace(/ /gu, "-");
}

module.exports = { GUIDE, leadingEmoji, options, startsWithEmoji, headingInfo, slug, walk };
