// Only reviewed English editorial copy belongs here. No inferred translations.
const guides = new Map([
  ["word-counter", ["Word Counter", "Check how many words are in a draft and how many distinct words it contains.", "Paste your draft into the text input and run the counter. Compare the total with the unique-word count, which ignores letter case.", "Red blue red → 3 words, 2 unique words."]],
  ["character-counter", ["Character Counter", "Measure the length of text with and without whitespace, or check its size in UTF-8 bytes.", "Paste your text and run the counter. Use the byte count for storage limits; it can differ from the character count.", "Hi € → 4 UTF-16 code units, 3 without whitespace, 6 UTF-8 bytes."]],
  ["line-counter", ["Line Counter", "Count blank and non-blank lines and locate the longest line in pasted text.", "Paste the lines with their original line breaks and run the counter. Check the longest line number before shortening it.", "A list containing “red”, a blank line, then “green” has 3 lines; line 3 is the longest at 5 characters."]],
  ["reading-time", ["Reading Time", "Estimate how long an article takes to read and how long the same script takes to say aloud.", "Paste the article or script and run the estimator. Compare the reading and speaking durations; they are estimates, not measurements.", "At 200 words per minute, a 400-word article takes about 2 minutes to read."]],
]);

// Rendering accepts only allowlisted route IDs; links and copy are source-owned.
export function guideMarkup(locale, kind, id, base = "") {
  if (locale !== "en") return "";
  const home = kind === "home";
  const guide = kind === "tool" ? guides.get(id) : undefined;
  if (!home && !guide) return "";
  const escape = (s) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const links = [...guides].filter(([slug]) => home || slug !== id).map(([slug, [label]]) =>
    `<li><a href="${escape(base.endsWith("/") ? base.slice(0, -1) : base)}/tools/${slug}/">${escape(label)}</a></li>`).join("");
  const detail = guide
    ? `<h2>${escape(guide[0])} guide</h2><p>${escape(guide[1])}</p><h3>How to use it</h3><p>${escape(guide[2])}</p><h3>Example</h3><p>${escape(guide[3])}</p>`
    : "<h2>Count and measure text</h2><p>Choose Word Counter for an article limit, Character Counter for a byte budget, or Reading Time to estimate the length of a talk.</p>";
  return `<section class="editorial-guide" aria-label="Text tool guide">${detail}<nav aria-label="Text tools"><ul>${links}</ul></nav></section>`;
}
