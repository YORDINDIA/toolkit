// Shared text-tool logic. Excluded from the impl manifest (helpers/ directory).
// No top-level DOM access: all code here runs in a Web Worker.
import { marked } from "marked";
import type { ToolResult, ToolRunContext, ToolRunInput } from "../../../core/types";

export type ToolFn = (input: ToolRunInput, context: ToolRunContext) => Promise<ToolResult>;

/* ------------------------------------------------------------------ */
/* Common helpers (also imported by developer tools)                    */
/* ------------------------------------------------------------------ */

export function requiredText(input: ToolRunInput): string {
  if (typeof input.text !== "string") throw new Error("Text input is required.");
  return input.text;
}

export function opt(input: ToolRunInput, key: string, fallback: unknown): unknown {
  const value = input.options?.[key];
  return value === undefined || value === null ? fallback : value;
}

export function sopt(input: ToolRunInput, key: string, fallback: string): string {
  const value = opt(input, key, fallback);
  return typeof value === "string" ? value : fallback;
}

export function bopt(input: ToolRunInput, key: string, fallback: boolean): boolean {
  const value = opt(input, key, fallback);
  if (typeof value === "boolean") return value;
  if (typeof value === "string") return value === "true" || value === "1" || value === "yes";
  return fallback;
}

export function nopt(input: ToolRunInput, key: string, fallback: number): number {
  const value = opt(input, key, fallback);
  const num = typeof value === "number" ? value : typeof value === "string" ? Number(value) : NaN;
  return Number.isFinite(num) ? num : fallback;
}

export function check(ctx: ToolRunContext): void {
  if (ctx.signal.aborted) throw new Error("Operation cancelled.");
}

export function tick(ctx: ToolRunContext, index: number, total: number, label: string): void {
  if (ctx.signal.aborted) throw new Error("Operation cancelled.");
  if (total > 200 && index % 250 === 0) ctx.onProgress?.(Math.round((index / total) * 100), label);
}

export function output(text: string, extra: Partial<ToolResult> = {}): ToolResult {
  return { text, preview: { kind: "text", data: text }, ...extra };
}

export function toLines(value: string): string[] {
  return value.split(/\r?\n/);
}

export function fromLines(lines: string[]): string {
  return lines.join("\n");
}

/** Remove dangerous markup without a DOM (marked output goes through here). */
export function sanitizeHtml(html: string): string {
  return html
    .replace(/<(script|style|iframe|object|embed|link|meta|base|form|svg)\b[^>]*>[\s\S]*?<\/\1>/gi, "")
    .replace(/<\/?(script|style|iframe|object|embed|link|meta|base|form|svg)\b[^>]*\/?>/gi, "")
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "")
    .replace(/(href|src|action)\s*=\s*(?:"\s*(?:javascript|data):[^"]*"|'\s*(?:javascript|data):[^']*'|(?:javascript|data):[^\s>]+)/gi, '$1="#"')
    .replace(/<!--[\s\S]*?-->/g, "");
}

export function escapeHtml(value: string): string {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

/* ------------------------------------------------------------------ */
/* Case conversion                                                      */
/* ------------------------------------------------------------------ */

const WORD_SPLIT = /[^A-Za-z0-9]+|(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])/;

export function wordsOf(value: string): string[] {
  return value.split(WORD_SPLIT).filter(Boolean);
}

export type CaseStyle =
  | "camel" | "pascal" | "snake" | "kebab" | "constant" | "dot" | "path"
  | "lower" | "upper" | "title" | "sentence" | "slug";

export function toCase(value: string, style: CaseStyle, separator = "-"): string {
  const words = wordsOf(value).map((w) => w.toLowerCase());
  if (!words.length) return "";
  switch (style) {
    case "camel": return words[0] + words.slice(1).map(cap).join("");
    case "pascal": return words.map(cap).join("");
    case "snake": return words.join("_");
    case "kebab": return words.join("-");
    case "constant": return words.join("_").toUpperCase();
    case "dot": return words.join(".");
    case "path": return words.join("/");
    case "lower": return value.toLowerCase();
    case "upper": return value.toUpperCase();
    case "title": return words.map(cap).join(" ");
    case "sentence": {
      const s = words.join(" ");
      return s.charAt(0).toUpperCase() + s.slice(1);
    }
    case "slug": return words.join(separator || "-").replace(/[^a-z0-9._~-]/gi, "").toLowerCase();
  }
}

function cap(word: string): string {
  return word ? word.charAt(0).toUpperCase() + word.slice(1) : word;
}

/* ------------------------------------------------------------------ */
/* Unicode fancy text                                                   */
/* ------------------------------------------------------------------ */

const LATIN = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

function mapAlphabet(from: string, to: string, text: string): string {
  const table = new Map<string, string>();
  const source = Array.from(from);
  const target = Array.from(to);
  for (let i = 0; i < source.length; i++) table.set(source[i], target[i] ?? source[i]);
  return Array.from(text, (ch) => table.get(ch) ?? ch).join("");
}

const FANCY: Record<string, (text: string) => string> = {
  bold: (t) => mapAlphabet(LATIN, "𝐀𝐁𝐂𝐃𝐄𝐅𝐆𝐇𝐈𝐉𝐊𝐋𝐌𝐍𝐎𝐏𝐐𝐑𝐒𝐓𝐔𝐕𝐖𝐗𝐘𝐙𝐚𝐛𝐜𝐝𝐞𝐟𝐠𝐡𝐢𝐣𝐤𝐥𝐦𝐧𝐨𝐩𝐪𝐫𝐬𝐭𝐮𝐯𝐰𝐱𝐲𝐳", t),
  italic: (t) => mapAlphabet(LATIN, "𝘈𝘉𝘊𝘋𝘌𝘍𝘎𝘏𝘐𝘑𝘒𝘓𝘔𝘕𝘖𝘗𝘘𝘙𝘚𝘛𝘜𝘝𝘞𝘟𝘠𝘡𝘢𝘣𝘤𝘥𝘦𝘧𝘨𝘩𝘪𝘫𝘬𝘭𝘮𝘯𝘰𝘱𝘲𝘳𝘴𝘵𝘶𝘷𝘸𝘹𝘺𝘻", t),
  script: (t) => mapAlphabet(LATIN, "𝒜ℬ𝒞𝒟ℰℱ𝒢ℋℐ𝒥𝒦ℒℳ𝒩𝒪𝒫𝒬ℛ𝒮𝒯𝒰𝒱𝒲𝒳𝒴𝒵𝒶𝒷𝒸𝒹ℯ𝒻ℊ𝒽𝒾𝒿𝓀𝓁𝓂𝓃ℴ𝓅𝓆𝓇𝓈𝓉𝓊𝓋𝓌𝓍𝓎𝓏", t),
  "bold-script": (t) => mapAlphabet(LATIN, "𝓐𝓑𝓒𝓓𝓔𝓕𝓖𝓗𝓘𝓙𝓚𝓛𝓜𝓝𝓞𝓟𝓠𝓡𝓢𝓣𝓤𝓥𝓦𝓧𝓨𝓩𝓪𝓫𝓬𝓭𝓮𝓯𝓰𝓱𝓲𝓳𝓴𝓵𝓶𝓷𝓸𝓹𝓺𝓻𝓼𝓽𝓾𝓿𝓌𝓍𝓎𝓏", t),
  sans: (t) => mapAlphabet(LATIN, "𝖠𝖡𝖢𝖣𝖤𝖥𝖦𝖧𝖨𝖩𝖪𝖫𝖬𝖭𝖮𝖯𝖰𝖱𝖲𝖳𝖴𝖵𝖶𝖷𝖸𝖹𝖺𝖻𝖼𝖽𝖾𝖿𝗀𝗁𝗂𝗃𝗄𝗅𝗆𝗇𝗈𝗉𝗊𝗋𝗌𝗍𝗎𝗏𝗐𝗑𝗒𝗓", t),
  monospace: (t) => mapAlphabet(LATIN, "𝙰𝙱𝙲𝙳𝙴𝙵𝙶𝙷𝙸𝙹𝙺𝙻𝙼𝙽𝙾𝙿𝚀𝚁𝚂𝚃𝚄𝚅𝚆𝚇𝚈𝚉𝚊𝚋𝚌𝚍𝚎𝚏𝚐𝚑𝚒𝚓𝚔𝚕𝚖𝚗𝚘𝚙𝚚𝚛𝚜𝚝𝚞𝚟𝚠𝚡𝚢𝚣", t),
  double: (t) => mapAlphabet(LATIN, "𝔸𝔹ℂ𝔻𝔼𝔽𝔾ℍ𝕀𝕁𝕂𝕃𝕄ℕ𝕆ℙℚℝ𝕊𝕋𝕌𝕍𝕎𝕏𝕐ℤ𝕒𝕓𝕔𝕕𝕖𝕗𝕘𝕙𝕚𝕛𝕜𝕝𝕞𝕟𝕠𝕡𝕢𝕣𝕤𝕥𝕦𝕧𝕨𝕩𝕪𝕫", t),
  bubble: (t) => mapAlphabet(LATIN, "ⒶⒷⒸⒹⒺⒻⒼⒽⒾⒿⓀⓁⓂⓃⓄⓅⓆⓇⓈⓉⓊⓋⓌⓍⓎⓏⓐⓑⓒⓓⓔⓕⓖⓗⓘⓙⓚⓛⓜⓝⓞⓟⓠⓡⓢⓣⓤⓥⓦⓧⓨⓩ", t),
  square: (t) => mapAlphabet(LATIN, "🅰🅱🅲🅳🅴🅵🅶🅷🅸🅹🅺🅻🅼🅽🅾🅿🆀🆁🆂🆃🆄🆅🆆🆇🆈🆉🅰🅱🅲🅳🅴🅵🅶🅷🅸🅹🅺🅻🅼🅽🅾🅿🆀🆁🆂🆃🆄🆅🆆🆇🆈🆉", t),
  "small-caps": (t) => mapAlphabet(LATIN, "ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘǫʀꜱᴛᴜᴠᴡxʏᴢᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘǫʀꜱᴛᴜᴠᴡxʏᴢ", t),
  upside: (t) => Array.from(t, (ch) => UPSIDE_DOWN.get(ch) ?? ch).reverse().join(""),
  strike: (t) => Array.from(t, (ch) => ch + "\u0336").join("").replace(/\u0336$/, ""),
};

const UPSIDE_DOWN = new Map<string, string>(
  "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,!?'\"()[]{}"
    .split("")
    .map((ch, i) => [ch, "ɐqɔpǝɟƃɥᴉɾʞlɯuodbɹsʇnʌʍxʎz∀ꓭϽᗡƎℲ⅁HIſ⋊⅂WNOԀΌᴚS⊥∩ΛMX⅄Z0ᄅƐㄣϛ9ㄥ86,.¡¿')(][{}".split("")[i] ?? ch] as [string, string]),
);

export function fancyText(text: string, style: string): string {
  const fn = FANCY[style];
  if (!fn) throw new Error(`Unknown fancy text style "${style}".`);
  return fn(text);
}

export function fancyStyles(): string[] {
  return Object.keys(FANCY);
}

export function toPlainFancy(text: string): string {
  const reverse = new Map<string, string>();
  for (const fn of Object.values(FANCY)) {
    const probe = fn(LATIN);
    const mapped = Array.from(probe);
    for (let i = 0; i < mapped.length; i++) {
      if (mapped[i] !== LATIN[i] && !reverse.has(mapped[i])) reverse.set(mapped[i], LATIN[i]);
    }
  }
  for (const [v, k] of UPSIDE_DOWN) if (!reverse.has(v)) reverse.set(v, k);
  return Array.from(text, (ch) => {
    if (reverse.has(ch)) return reverse.get(ch)!;
    const decomposed = ch.normalize("NFKD").replace(/[\u0300-\u036f\u0336]/g, "");
    return decomposed || ch;
  }).join("");
}

/* ------------------------------------------------------------------ */
/* Diff (LCS over lines)                                                */
/* ------------------------------------------------------------------ */

export interface DiffRow { type: "equal" | "add" | "remove"; text: string }

/** Visit the deterministic line alignment; -1 means that side has no line. */
export function visitLineDiff(
  a: readonly string[],
  b: readonly string[],
  visit: (leftIndex: number, rightIndex: number) => void,
): void {
  let prefix = 0;
  // Backtracking always consumes equal leading lines. Starting at that
  // same cell preserves ordering even when repeated lines make ties possible.
  while (prefix < a.length && prefix < b.length && a[prefix] === b[prefix]) {
    visit(prefix, prefix);
    prefix++;
  }
  const n = a.length - prefix;
  const m = b.length - prefix;
  let i = 0;
  let j = 0;
  if (n && m) {
    const dp: Uint32Array[] = Array.from({ length: n + 1 }, () => new Uint32Array(m + 1));
    for (let x = n - 1; x >= 0; x--) {
      const line = a[prefix + x];
      const row = dp[x];
      const next = dp[x + 1];
      for (let y = m - 1; y >= 0; y--) {
        row[y] = line === b[prefix + y] ? next[y + 1] + 1 : Math.max(next[y], row[y + 1]);
      }
    }
    while (i < n && j < m) {
      if (a[prefix + i] === b[prefix + j]) {
        visit(prefix + i++, prefix + j++);
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        visit(prefix + i++, -1);
      } else {
        visit(-1, prefix + j++);
      }
    }
  }
  while (i < n) visit(prefix + i++, -1);
  while (j < m) visit(-1, prefix + j++);
}

export function diffLines(left: string, right: string): DiffRow[] {
  const a = toLines(left);
  const b = toLines(right);
  if (a.length * b.length > 4_000_000) throw new Error("Diff input is too large (limit 4 million line pairs).");
  const rows: DiffRow[] = [];
  visitLineDiff(a, b, (i, j) => {
    if (i < 0) rows.push({ type: "add", text: b[j] });
    else if (j < 0) rows.push({ type: "remove", text: a[i] });
    else rows.push({ type: "equal", text: a[i] });
  });
  return rows;
}

export function diffToText(rows: DiffRow[]): string {
  return rows.map((r) => `${r.type === "add" ? "+" : r.type === "remove" ? "-" : " "} ${r.text}`).join("\n");
}

export function diffToHtml(rows: DiffRow[]): string {
  const body = rows.map((r) => {
    const prefix = r.type === "add" ? "+" : r.type === "remove" ? "-" : " ";
    return `<div class="dsh-diff-${r.type}"><span>${prefix}</span> ${escapeHtml(r.text)}</div>`;
  }).join("");
  return `<div class="dsh-diff">${body}</div>`;
}

/** Second text may arrive via options or a handoff. */
export function secondText(input: ToolRunInput): string {
  const candidates = [input.options?.second, input.options?.compare, input.options?.right, input.handoff];
  for (const candidate of candidates) {
    if (typeof candidate === "string") return candidate;
    if (candidate && typeof candidate === "object" && "text" in candidate && typeof (candidate as { text: unknown }).text === "string") {
      return (candidate as { text: string }).text;
    }
  }
  throw new Error("A second text is required. Supply it as the 'second' option or a handoff.");
}

/* ------------------------------------------------------------------ */
/* Text tools                                                          */
/* ------------------------------------------------------------------ */

const T: Record<string, ToolFn> = {};

function renderMarkdown(input: ToolRunInput, ctx: ToolRunContext): Promise<ToolResult> {
  check(ctx);
  const md = requiredText(input);
  const html = sanitizeHtml(markedParse(md));
  ctx.onProgress?.(100, "Rendered");
  return Promise.resolve({
    text: html,
    html,
    preview: { kind: "html", data: html, caption: "Sanitized HTML preview" },
    metadata: { characters: md.length, lines: toLines(md).length },
  });
}

// Kept as a function so the import stays synchronous and worker-safe.
function markedParse(md: string): string {
  const parsed = marked.parse(md);
  return typeof parsed === "string" ? parsed : "";
}

T["markdown-editor"] = renderMarkdown;
T["markdown-preview"] = renderMarkdown;
T["markdown-to-html"] = renderMarkdown;

T["text-cleaner"] = async (input, ctx) => {
  let lines = toLines(requiredText(input));
  if (bopt(input, "trim", true)) lines = lines.map((l) => l.trim());
  if (bopt(input, "removeEmptyLines", true)) lines = lines.filter((l) => l.length > 0);
  if (bopt(input, "collapseSpaces", true)) lines = lines.map((l) => l.replace(/[ \t]+/g, " "));
  if (bopt(input, "dedupe", false)) lines = Array.from(new Set(lines));
  const sort = sopt(input, "sort", "none");
  if (sort !== "none") {
    tick(ctx, 0, lines.length, "Sorting");
    lines.sort((a, b) => (sort === "length" ? a.length - b.length : bopt(input, "caseInsensitive", true) ? a.localeCompare(b, undefined, { sensitivity: "base" }) : a.localeCompare(b)));
  }
  if (bopt(input, "finalNewline", false)) return output(fromLines(lines) + "\n", { metadata: { lines: lines.length } });
  return output(fromLines(lines), { metadata: { lines: lines.length } });
};

T["text-analyzer"] = async (input, ctx) => {
  const text = requiredText(input);
  const chars = text.length;
  const words = text.match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? [];
  const sentences = text.split(/[.!?]+(?:\s|$)/).filter((s) => s.trim().length > 0);
  const paragraphs = text.split(/\n\s*\n/).filter((p) => p.trim().length > 0);
  const lines = toLines(text);
  tick(ctx, chars, Math.max(chars, 1), "Analyzing");
  const data = {
    characters: chars,
    charactersNoSpaces: text.replace(/\s/g, "").length,
    bytes: new TextEncoder().encode(text).length,
    words: words.length,
    uniqueWords: new Set(words.map((w) => w.toLowerCase())).size,
    sentences: sentences.length,
    paragraphs: paragraphs.length,
    lines: lines.length,
    blankLines: lines.filter((l) => !l.trim()).length,
    readingMinutes: Math.round((words.length / 200) * 100) / 100,
    speakingMinutes: Math.round((words.length / 130) * 100) / 100,
    averageWordLength: words.length ? Math.round((words.reduce((s, w) => s + w.length, 0) / words.length) * 100) / 100 : 0,
  };
  return output(JSON.stringify(data, null, 2), { json: data, preview: { kind: "text", data: JSON.stringify(data, null, 2) }, metadata: { words: data.words, characters: chars } });
};

T["word-counter"] = async (input, ctx) => {
  const words = requiredText(input).match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? [];
  tick(ctx, words.length, Math.max(words.length, 1), "Counting");
  const data = { words: words.length, uniqueWords: new Set(words.map((w) => w.toLowerCase())).size };
  return output(`Words: ${data.words}\nUnique words: ${data.uniqueWords}`, { json: data, metadata: data });
};

T["character-counter"] = async (input, ctx) => {
  const text = requiredText(input);
  tick(ctx, text.length, Math.max(text.length, 1), "Counting");
  const data = {
    characters: text.length,
    charactersNoSpaces: text.replace(/\s/g, "").length,
    bytes: new TextEncoder().encode(text).length,
    codePoints: Array.from(text).length,
  };
  return output(`Characters: ${data.characters}\nWithout spaces: ${data.charactersNoSpaces}\nBytes: ${data.bytes}`, { json: data, metadata: data });
};

T["reading-time"] = async (input, ctx) => {
  const words = (requiredText(input).match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? []).length;
  tick(ctx, words, Math.max(words, 1), "Estimating");
  const wpm = Math.max(1, nopt(input, "wpm", 200));
  const spm = Math.max(1, nopt(input, "spm", 130));
  const data = { words, readingMinutes: Math.round((words / wpm) * 100) / 100, speakingMinutes: Math.round((words / spm) * 100) / 100 };
  return output(`Reading: ${data.readingMinutes} min\nSpeaking: ${data.speakingMinutes} min`, { json: data, metadata: data });
};

T["remove-duplicate-lines"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const ignoreCase = bopt(input, "ignoreCase", false);
  const keepLast = bopt(input, "keepLast", false);
  const seen = new Set<string>();
  const kept: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    tick(ctx, i, lines.length, "Deduplicating");
    const key = ignoreCase ? lines[i].toLowerCase() : lines[i];
    if (!seen.has(key)) { seen.add(key); kept.push(lines[i]); }
    else if (keepLast) { const at = kept.findIndex((l) => (ignoreCase ? l.toLowerCase() : l) === key); if (at >= 0) kept[at] = lines[i]; }
  }
  return output(fromLines(kept), { metadata: { removed: lines.length - kept.length } });
};

T["sort-lines"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const mode = sopt(input, "mode", "alphabetical");
  const descending = bopt(input, "descending", false);
  tick(ctx, 0, lines.length, "Sorting");
  const collator = new Intl.Collator(undefined, { numeric: mode === "natural", sensitivity: bopt(input, "ignoreCase", true) ? "base" : "variant" });
  lines.sort((a, b) => {
    let cmp = mode === "length" ? a.length - b.length : collator.compare(a, b);
    if (!cmp && mode !== "length") cmp = a.localeCompare(b);
    return descending ? -cmp : cmp;
  });
  return output(fromLines(lines));
};

T["reverse-lines"] = async (input) => output(fromLines(toLines(requiredText(input)).reverse()));

T["remove-empty-lines"] = async (input) => {
  const lines = toLines(requiredText(input)).filter((l) => l.trim().length > 0);
  return output(fromLines(lines), { metadata: { lines: lines.length } });
};

function extract(input: ToolRunInput, ctx: ToolRunContext, re: RegExp, label: string): Promise<ToolResult> {
  const text = requiredText(input);
  const matches = text.match(re) ?? [];
  tick(ctx, matches.length, Math.max(matches.length, 1), label);
  const unique = Array.from(new Set(matches));
  return Promise.resolve(output(unique.join("\n"), { json: unique, metadata: { count: unique.length } }));
}

T["extract-urls"] = async (input, ctx) => {
  const text = requiredText(input);
  const matches = (text.match(/https?:\/\/[^\s<>"')\]]+|www\.[^\s<>"')\]]+/gi) ?? [])
    .map((url) => url.replace(/[.,;:!?]+$/, ""));
  const unique = Array.from(new Set(matches));
  tick(ctx, unique.length, Math.max(unique.length, 1), "Extracting URLs");
  return output(unique.join("\n"), { json: unique, metadata: { count: unique.length } });
};
T["extract-emails"] = (input, ctx) => extract(input, ctx, /[\p{L}\p{N}._%+-]+@[\p{L}\p{N}.-]+\.[\p{L}]{2,}/gu, "Extracting emails");
T["extract-hashtags"] = (input, ctx) => extract(input, ctx, /#[\p{L}\p{N}_]+/gu, "Extracting hashtags");
T["extract-mentions"] = (input, ctx) => extract(input, ctx, /@[\p{L}\p{N}_]+/gu, "Extracting mentions");
T["extract-numbers"] = (input, ctx) => extract(input, ctx, /-?\b\d+(?:\.\d+)?(?:e[+-]?\d+)?\b/gi, "Extracting numbers");
T["extract-phone-numbers"] = (input, ctx) => extract(input, ctx, /(?:\+?\d{1,3}[\s.-]?)?(?:\(\d{2,4}\)[\s.-]?)?\d{3,4}[\s.-]\d{3,4}(?:[\s.-]\d{2,4})?/g, "Extracting phone numbers");

const CASE_MAP: Record<string, CaseStyle> = {
  "camel-case": "camel", "pascal-case": "pascal", "snake-case": "snake", "kebab-case": "kebab",
  "constant-case": "constant", "dot-case": "dot", "path-case": "path", lowercase: "lower",
  uppercase: "upper", "title-case": "title", "sentence-case": "sentence", "slug-generator": "slug",
};

for (const [id, style] of Object.entries(CASE_MAP)) {
  T[id] = async (input, ctx) => {
    const value = requiredText(input);
    tick(ctx, value.length, Math.max(value.length, 1), "Converting case");
    return output(toCase(value, style, sopt(input, "separator", "-")));
  };
}

T["case-converter"] = async (input, ctx) => {
  const value = requiredText(input);
  const target = sopt(input, "target", "lower") as CaseStyle;
  if (!(target in CASE_MAP || ["lower", "upper", "title", "sentence", "camel", "pascal", "snake", "kebab", "constant", "dot", "path", "slug"].includes(target))) {
    throw new Error(`Unknown case style "${target}".`);
  }
  tick(ctx, value.length, Math.max(value.length, 1), "Converting case");
  return output(toCase(value, target, sopt(input, "separator", "-")));
};

T["lorem-ipsum"] = async (input, ctx) => {
  const unit = sopt(input, "unit", "paragraphs");
  const count = Math.max(1, Math.min(100, nopt(input, "count", 3)));
  const bank = "lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat duis aute irure in reprehenderit voluptate velit esse cillum eu fugiat nulla pariatur excepteur sint occaecat cupidatat non proident sunt culpa qui officia deserunt mollit anim id est laborum".split(" ");
  let seed = nopt(input, "seed", 42) >>> 0;
  const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 0x100000000; };
  const sentence = (n: number) => {
    const words = Array.from({ length: n }, () => bank[Math.floor(rand() * bank.length)]);
    return words[0].charAt(0).toUpperCase() + words.slice(1).join(" ") + ".";
  };
  const result: string[] = [];
  for (let i = 0; i < count; i++) {
    tick(ctx, i, count, "Generating");
    if (unit === "words") result.push(bank[Math.floor(rand() * bank.length)]);
    else if (unit === "sentences") result.push(sentence(6 + Math.floor(rand() * 10)));
    else result.push(Array.from({ length: 3 + Math.floor(rand() * 4) }, () => sentence(6 + Math.floor(rand() * 10))).join(" "));
  }
  const text = unit === "words" ? result.join(" ") : result.join(unit === "sentences" ? " " : "\n\n");
  return output(text);
};

function doDiff(input: ToolRunInput, ctx: ToolRunContext): Promise<ToolResult> {
  const left = requiredText(input);
  const right = secondText(input);
  const rows = diffLines(left, right);
  const context = Math.max(0, nopt(input, "context", 3));
  if (context > 0) {
    const keep = new Set<number>();
    rows.forEach((r, i) => { if (r.type !== "equal") for (let k = Math.max(0, i - context); k <= Math.min(rows.length - 1, i + context); k++) keep.add(k); });
    const selected = rows.filter((_, i) => keep.has(i));
    const text = diffToText(selected);
    return Promise.resolve({ text, html: diffToHtml(selected), preview: { kind: "diff", data: text }, metadata: { added: rows.filter((r) => r.type === "add").length, removed: rows.filter((r) => r.type === "remove").length } });
  }
  const text = diffToText(rows);
  return Promise.resolve({ text, html: diffToHtml(rows), preview: { kind: "diff", data: text }, metadata: { added: rows.filter((r) => r.type === "add").length, removed: rows.filter((r) => r.type === "remove").length } });
}

T["text-diff"] = doDiff;
T["markdown-diff"] = doDiff;

T["find-replace"] = async (input, ctx) => {
  const text = requiredText(input);
  const search = sopt(input, "search", "");
  if (!search) throw new Error("A non-empty 'search' option is required.");
  const replacement = sopt(input, "replace", "");
  const useRegex = bopt(input, "regex", false);
  const flags = sopt(input, "flags", "g").replace(/[^gimsuy]/g, "");
  let re: RegExp;
  try { re = useRegex ? new RegExp(search, flags) : new RegExp(search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), flags || "g"); }
  catch (err) { throw new Error(`Invalid search pattern: ${(err as Error).message}`); }
  const matches = text.match(new RegExp(re.source, re.flags.includes("g") ? re.flags : re.flags + "g")) ?? [];
  tick(ctx, matches.length, Math.max(matches.length, 1), "Replacing");
  const replaced = text.replace(re, replacement);
  return output(replaced, { metadata: { replacements: matches.length } });
};

T["line-numbers"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const mode = sopt(input, "mode", "add");
  if (mode === "remove") {
    return output(fromLines(lines.map((l) => l.replace(/^\s*\d+[\s:.)|-]+\s*/, ""))));
  }
  const start = nopt(input, "start", 1);
  const sep = sopt(input, "separator", ": ");
  const width = Math.max(1, String(start + lines.length - 1).length);
  const padded = bopt(input, "pad", true);
  const result = lines.map((l, i) => `${padded ? String(start + i).padStart(width, " ") : start + i}${sep}${l}`);
  tick(ctx, lines.length, Math.max(lines.length, 1), "Numbering");
  return output(fromLines(result));
};

T["whitespace-visualizer"] = async (input, ctx) => {
  const text = requiredText(input);
  const map: Record<string, string> = { " ": "·", "\t": "→", "\u00a0": "⍽", "\r": "␍", "\n": "␊", "\u200b": "⌀", "\ufeff": "⌀" };
  let visible = "";
  for (let i = 0; i < text.length; i++) { tick(ctx, i, text.length, "Visualizing"); visible += map[text[i]] ?? text[i]; }
  return output(visible, { html: `<pre>${escapeHtml(visible)}</pre>`, preview: { kind: "html", data: `<pre>${escapeHtml(visible)}</pre>` } });
};

T["html-to-markdown"] = async (input, ctx) => {
  const clean = sanitizeHtml(requiredText(input))
    .replace(/<h([1-6])[^>]*>([\s\S]*?)<\/h\1>/gi, (_, n, c) => `${"#".repeat(Number(n))} ${c}\n\n`)
    .replace(/<(strong|b)[^>]*>([\s\S]*?)<\/(\1)>/gi, "**$2**")
    .replace(/<(em|i)[^>]*>([\s\S]*?)<\/(\1)>/gi, "*$2*")
    .replace(/<a[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/gi, "[$2]($1)")
    .replace(/<img[^>]*src="([^"]*)"[^>]*alt="([^"]*)"[^>]*>/gi, "![$2]($1)")
    .replace(/<li[^>]*>([\s\S]*?)<\/li>/gi, "- $1\n")
    .replace(/<\/?(ul|ol|p|div|br|blockquote|pre|code|tr)[^>]*>/gi, "\n")
    .replace(/<[^>]+>/g, "")
    .replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"')
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  tick(ctx, clean.length, Math.max(clean.length, 1), "Converting");
  return output(clean);
};

function githubAnchor(heading: string, used: Map<string, number>): string {
  const base = heading.toLowerCase().trim().replace(/[^\p{L}\p{N} -]/gu, "").replace(/ /g, "-").replace(/-+/g, "-");
  const count = used.get(base) ?? 0;
  used.set(base, count + 1);
  return count ? `${base}-${count}` : base;
}

T["markdown-toc"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const used = new Map<string, number>();
  const entries: Array<{ level: number; title: string; anchor: string }> = [];
  let inFence = false;
  for (let i = 0; i < lines.length; i++) {
    tick(ctx, i, lines.length, "Building TOC");
    if (/^\s*(```|~~~)/.test(lines[i])) { inFence = !inFence; continue; }
    if (inFence) continue;
    const match = lines[i].match(/^(#{1,6})\s+(.+?)\s*#*\s*$/);
    if (match) entries.push({ level: match[1].length, title: match[2], anchor: githubAnchor(match[2], used) });
  }
  const md = entries.map((e) => `${"  ".repeat(e.level - 1)}- [${e.title}](#${e.anchor})`).join("\n");
  return output(md, { json: entries, metadata: { headings: entries.length } });
};

T["markdown-link-extractor"] = async (input, ctx) => {
  const text = requiredText(input);
  const links: Array<{ kind: string; label: string; url: string }> = [];
  const inline = /(!?)\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g;
  const refs = /^\s*\[([^\]]+)\]:\s*(\S+)/gm;
  let m: RegExpExecArray | null;
  while ((m = inline.exec(text))) links.push({ kind: m[1] ? "image" : "link", label: m[2], url: m[3] });
  while ((m = refs.exec(text))) links.push({ kind: "reference", label: m[1], url: m[2] });
  const autolinks = text.match(/<(https?:\/\/[^>]+)>/g) ?? [];
  for (const a of autolinks) links.push({ kind: "autolink", label: a.slice(1, -1), url: a.slice(1, -1) });
  tick(ctx, links.length, Math.max(links.length, 1), "Extracting links");
  return output(JSON.stringify(links, null, 2), { json: links, metadata: { count: links.length } });
};

T["markdown-formatter"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  let inFence = false;
  const formatted = lines.map((line, i) => {
    tick(ctx, i, lines.length, "Formatting");
    if (/^\s*(```|~~~)/.test(line)) { inFence = !inFence; return line.trimEnd(); }
    if (inFence) return line;
    return line
      .replace(/^\s*(#{1,6})([^#\s])/, "$1 $2")
      .replace(/^\s*[-*+](?!\s)/, "- ")
      .replace(/^\s*(\d+)\.(?!\s)/, "$1. ")
      .trimEnd();
  });
  return output(formatted.join("\n").replace(/\n{4,}/g, "\n\n\n").trim() + "\n");
};

T["duplicate-word-finder"] = async (input, ctx) => {
  const words = requiredText(input).toLowerCase().match(/\p{L}[\p{L}'’-]*/gu) ?? [];
  const counts = new Map<string, number>();
  const adjacent = new Set<string>();
  for (let i = 0; i < words.length; i++) {
    tick(ctx, i, words.length, "Counting");
    const word = words[i];
    counts.set(word, (counts.get(word) ?? 0) + 1);
    if (word === words[i - 1]) adjacent.add(word);
  }
  const repeatedEntries = Array.from(counts.entries()).filter(([, count]) => count > 1);
  const repeated = [...repeatedEntries].sort((a, b) => b[1] - a[1]).map(([word, count]) => `${word}: ${count}`);
  const doubles = [...adjacent];
  const text = `Repeated words\n${repeated.join("\n") || "none"}\n\nImmediate doubles\n${doubles.join(", ") || "none"}`;
  return output(text, { json: { repeated: repeatedEntries, doubles }, metadata: { repeated: repeated.length, doubles: doubles.length } });
};

T["repeated-phrase-finder"] = async (input, ctx) => {
  const n = Math.max(2, Math.min(12, nopt(input, "n", 3)));
  const words = requiredText(input).toLowerCase().match(/\p{L}[\p{L}'’-]*/gu) ?? [];
  const counts = new Map<string, number>();
  for (let i = 0; i + n <= words.length; i++) {
    tick(ctx, i, words.length, "Scanning phrases");
    const phrase = words.slice(i, i + n).join(" ");
    counts.set(phrase, (counts.get(phrase) ?? 0) + 1);
  }
  const repeated = Array.from(counts.entries()).filter(([, c]) => c > 1).sort((a, b) => b[1] - a[1]).slice(0, 200);
  return output(repeated.map(([p, c]) => `${p}: ${c}`).join("\n") || "No repeated phrases.", { json: repeated, metadata: { count: repeated.length } });
};

T["shuffle-lines"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  let seed = nopt(input, "seed", Date.now() % 0x100000000) >>> 0;
  const rand = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 0x100000000; };
  for (let i = lines.length - 1; i > 0; i--) {
    tick(ctx, i, lines.length, "Shuffling");
    const j = Math.floor(rand() * (i + 1));
    [lines[i], lines[j]] = [lines[j], lines[i]];
  }
  return output(fromLines(lines), { metadata: { seed } });
};

T["trim-whitespace"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const all = bopt(input, "all", false);
  const result = lines.map((l, i) => { tick(ctx, i, lines.length, "Trimming"); return all ? l.replace(/\s+/g, " ").trim() : l.replace(/^[ \t]+|[ \t]+$/g, ""); });
  return output(fromLines(result));
};

T["remove-extra-spaces"] = async (input, ctx) => {
  const text = requiredText(input);
  const result = text.replace(/[ \t]{2,}/g, " ").split("\n").map((l) => l.replace(/^\s+|\s+$/g, "")).join("\n");
  tick(ctx, text.length, Math.max(text.length, 1), "Cleaning");
  return output(result);
};

T["strip-html-tags"] = async (input, ctx) => {
  const text = sanitizeHtml(requiredText(input))
    .replace(/<[^>]+>/g, "")
    .replace(/&(?:nbsp|#160);/gi, " ").replace(/&amp;/gi, "&").replace(/&lt;/gi, "<").replace(/&gt;/gi, ">").replace(/&quot;/gi, '"').replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)))
    .replace(/[ \t]{2,}/g, " ").replace(/\n{3,}/g, "\n\n").trim();
  tick(ctx, text.length, Math.max(text.length, 1), "Stripping");
  return output(text);
};

T["smart-quotes"] = async (input) => {
  const text = requiredText(input)
    .replace(/[\u2018\u2019\u201A\u201B]/g, "'")
    .replace(/[\u201C\u201D\u201E\u201F]/g, '"')
    .replace(/[\u2013\u2014]/g, "-")
    .replace(/\u2026/g, "...")
    .replace(/\u00a0/g, " ");
  return output(text);
};

T["sentence-counter"] = async (input, ctx) => {
  const text = requiredText(input);
  const sentences = text.split(/[.!?]+(?:\s|$)/).filter((s) => s.trim().length > 0);
  const words = text.match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? [];
  tick(ctx, words.length, Math.max(words.length, 1), "Counting");
  const data = { sentences: sentences.length, words: words.length, averageWordsPerSentence: sentences.length ? Math.round((words.length / sentences.length) * 100) / 100 : 0 };
  return output(`Sentences: ${data.sentences}\nAverage words per sentence: ${data.averageWordsPerSentence}`, { json: data, metadata: data });
};

T["paragraph-counter"] = async (input, ctx) => {
  const paragraphs = requiredText(input).split(/\n\s*\n/).filter((p) => p.trim().length > 0);
  const data = paragraphs.map((p, i) => {
    tick(ctx, i, paragraphs.length, "Counting");
    return { index: i + 1, words: (p.match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? []).length, characters: p.trim().length };
  });
  const text = `Paragraphs: ${data.length}\n` + data.map((p) => `Paragraph ${p.index}: ${p.words} words, ${p.characters} characters`).join("\n");
  return output(text, { json: { count: data.length, paragraphs: data }, metadata: { paragraphs: data.length } });
};

T["line-counter"] = async (input, ctx) => {
  const lines = toLines(requiredText(input));
  const longest = lines.reduce((best, l, i) => (l.length > best.length ? { index: i + 1, length: l.length } : best), { index: 0, length: 0 });
  tick(ctx, lines.length, Math.max(lines.length, 1), "Counting");
  const data = { lines: lines.length, nonBlank: lines.filter((l) => l.trim()).length, blank: lines.filter((l) => !l.trim()).length, longestLine: longest.index, longestLength: longest.length };
  return output(`Lines: ${data.lines}\nNon-blank: ${data.nonBlank}\nBlank: ${data.blank}\nLongest line: ${data.longestLength} characters (line ${data.longestLine})`, { json: data, metadata: data });
};

T["fancy-text-generator"] = async (input, ctx) => {
  const text = requiredText(input);
  // The preset passes the tool id as style. Use the tool default when the style is not a known style.
  const requested = sopt(input, "style", "bold");
  const style = FANCY[requested] ? requested : "bold";
  tick(ctx, text.length, Math.max(text.length, 1), "Styling");
  const all = bopt(input, "all", false);
  if (all) {
    const lines = fancyStyles().map((s) => `${s}: ${fancyText(text, s)}`);
    return output(lines.join("\n"), { json: Object.fromEntries(fancyStyles().map((s) => [s, fancyText(text, s)])) });
  }
  return output(fancyText(text, style));
};

for (const [id, style] of Object.entries({
  "bold-text-generator": "bold", "italic-text-generator": "italic", "cursive-text-generator": "script",
  "strikethrough-text": "strike", "upside-down-text": "upside", "small-caps-text": "small-caps",
  "bubble-text": "bubble",
})) {
  T[id] = async (input, ctx) => { const text = requiredText(input); tick(ctx, text.length, Math.max(text.length, 1), "Styling"); return output(fancyText(text, style)); };
}

T["fancy-to-plain-text"] = async (input, ctx) => {
  const text = requiredText(input);
  tick(ctx, text.length, Math.max(text.length, 1), "Normalizing");
  return output(toPlainFancy(text));
};

T["unicode-inspector"] = async (input, ctx) => {
  const chars = Array.from(requiredText(input));
  const rows = chars.map((ch, i) => {
    tick(ctx, i, chars.length, "Inspecting");
    const cp = ch.codePointAt(0)!;
    const utf8 = Array.from(new TextEncoder().encode(ch), (b) => b.toString(16).padStart(2, "0").toUpperCase()).join(" ");
    const utf16 = ch.length === 2 ? `${cp.toString(16).toUpperCase().padStart(4, "0")} (surrogate pair)` : cp.toString(16).toUpperCase().padStart(4, "0");
    const kind = /^\s$/u.test(ch) ? "whitespace" : /\p{L}/u.test(ch) ? "letter" : /\p{N}/u.test(ch) ? "number" : /\p{P}/u.test(ch) ? "punctuation" : "symbol";
    return { index: i, char: ch, codePoint: `U+${cp.toString(16).toUpperCase().padStart(4, "0")}`, decimal: cp, utf8, utf16, type: kind };
  });
  const text = rows.map((r) => `${String(r.index).padStart(4)}  ${r.char}\t${r.codePoint}\t${r.utf8}\t${r.type}`).join("\n");
  return output(text, { json: rows, metadata: { characters: rows.length } });
};

T["text-redactor"] = async (input, ctx) => {
  let text = requiredText(input);
  const replacement = sopt(input, "replacement", "[REDACTED]");
  if (bopt(input, "emails", true)) text = text.replace(/[\p{L}\p{N}._%+-]+@[\p{L}\p{N}.-]+\.[\p{L}]{2,}/gu, replacement);
  if (bopt(input, "phones", true)) text = text.replace(/(?:\+?\d{1,3}[\s.-]?)?(?:\(\d{2,4}\)[\s.-]?)?\d{3,4}[\s.-]\d{3,4}(?:[\s.-]\d{2,4})?/g, replacement);
  if (bopt(input, "cards", true)) text = text.replace(/\b(?:\d[ -]?){13,19}\b/g, replacement);
  if (bopt(input, "names", false)) text = text.replace(/\b[A-Z][a-z]+(?:\s+[A-Z][a-z]+)+\b/g, replacement);
  tick(ctx, text.length, Math.max(text.length, 1), "Redacting");
  return output(text);
};

export const TEXT_TOOLS: Readonly<Record<string, ToolFn>> = T;

export async function runTextTool(id: string, input: ToolRunInput, context: ToolRunContext): Promise<ToolResult> {
  check(context);
  const fn = T[id];
  if (!fn) throw new Error(`Unknown text implementation "${id}".`);
  return fn(input, context);
}

T["social-character-counter"] = async (input, ctx) => {
  const text = requiredText(input);
  const platform = sopt(input, "platform", "twitter");
  const limits: Record<string, number> = { twitter: 280, instagram: 2200, linkedin: 3000, facebook: 63206, tiktok: 1500 };
  const limit = nopt(input, "limit", limits[platform] ?? 280);
  tick(ctx, text.length, Math.max(text.length, 1), "Counting");
  const data = { characters: text.length, limit, remaining: limit - text.length, over: text.length > limit };
  return output(`${text.length} / ${limit} characters (${data.remaining >= 0 ? `${data.remaining} left` : `${-data.remaining} over`})`, { json: data, metadata: data });
};

const CASE_ALIAS: Record<string, string> = {
  camel: "camel-case", pascal: "pascal-case", snake: "snake-case", kebab: "kebab-case",
  slug: "slug-generator", constant: "constant-case", dot: "dot-case", path: "path-case",
  lower: "lowercase", upper: "uppercase", title: "title-case", sentence: "sentence-case",
};

const FOCUS_ALIAS: Record<string, string> = {
  words: "word-counter", characters: "character-counter", reading: "reading-time",
  duplicates: "duplicate-word-finder", phrases: "repeated-phrase-finder",
  sentences: "sentence-counter", paragraphs: "paragraph-counter", lines: "line-counter",
  social: "social-character-counter",
};

/** Resolve catalog alias presets (mode/op/kind/case/style/focus) to a tool, then run it. */
export async function runTextAlias(id: string, input: ToolRunInput, context: ToolRunContext): Promise<ToolResult> {
  check(context);
  for (const key of ["mode", "op", "kind", "case", "style", "focus"] as const) {
    const value = input.options?.[key];
    if (typeof value !== "string") continue;
    const target = key === "case" ? CASE_ALIAS[value] : key === "focus" ? FOCUS_ALIAS[value] : T[value] ? value : undefined;
    if (target && target !== id && T[target]) return T[target](input, context);
  }
  return runTextTool(id, input, context);
}
