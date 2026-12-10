import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it, vi } from "vitest";
import { loadImplementation } from "../../../src/core/runner";
import type { ToolRunContext, ToolRunInput } from "../../../src/core/types";

const ROOT = process.cwd();
const map = readFileSync(join(ROOT, "reports/impl-map.md"), "utf8");

interface Alias { name: string; preset: Record<string, unknown> }
interface Entry { id: string; aliases: Alias[] }

function parseEntries(): Entry[] {
  const entries: Entry[] = [];
  for (const line of map.split("\n")) {
    const match = line.match(/^\| `([^`]+)` \| text-data-dev \| (.+) \|$/);
    if (!match) continue;
    const aliases: Alias[] = [];
    const aliasRe = /(?:\*\*)?([a-z][\w-]*)(?:\*\*)?(?:\s+`(\{[^`]*\})`)?/g;
    let m: RegExpExecArray | null;
    while ((m = aliasRe.exec(match[2]))) {
      aliases.push({ name: m[1], preset: m[2] ? JSON.parse(m[2]) as Record<string, unknown> : {} });
    }
    entries.push({ id: match[1], aliases });
  }
  return entries;
}

function baseInput(id: string, alias: Alias): ToolRunInput {
  const overrides: Record<string, { text?: string; options?: Record<string, unknown> }> = {
    "extract-phone-numbers": { text: "Call +1 415 555 2671 or 020 7946 0958." },
    "conventional-commit": { options: { description: "add parser" } },
    "git-branch-name": { text: "add parser for X" },
    "hex-decoder": { text: "48656c6c6f" },
    "base64-decode": { text: "aGVsbG8=" },
    "curl-converter": { text: "curl -X GET 'https://example.com'" },
    "semver-calculator": { text: "1.2.3" },
    "semver-parser": { text: "1.2.3-beta.1+build.2" },
    "github-url-parser": { text: "https://github.com/acme/widgets/tree/main/src" },
    "git-commands": { options: { query: "commit" } },
    "mime-lookup": { text: "json" },
    "weighted-average": { options: { weights: "1 2 3 4 5" } },
    "ip-range-to-cidr": { text: "192.168.0.1 - 192.168.0.20" },
    "csv-merge-columns": { options: { columns: "a,b" } },
    "sql-insert-generator": { text: '[{"a":1,"b":"x"}]' },
    "query-string-builder": { options: { params: { a: 1, b: "two" } } },
    "ipv6-calculator": { text: "2001:db8::1/64" },
    "ip-converter": { text: "192.168.1.1" },
    "utm-builder": { options: { url: "https://example.com/page" } },
  };
  const override = overrides[alias.name] ?? {};
  const text = override.text ?? (() => {
    if (id === "csv-studio") {
      if (alias.name === "json-to-csv" || alias.name === "json-to-sql") return '[{"a":1,"b":"x"}]';
      if (alias.name === "tsv-to-csv") return "a\tb\n1\t2";
      return "a,b\n1,2\n3,4";
    }
    if (id === "json-studio") return alias.name === "json-unescape" ? '"hello\\nworld"' : '{"a":1,"b":[2,3]}';
    if (id === "statistics-calculator") return "1 2 3 4 5";
    if (id === "text-analyzer") return "Hello world. One two three.";
    if (id === "text-cleaner") return "  b  \na\na\n";
    if (id === "extract-urls") return "https://example.com a@b.com #tag @user 42";
    if (id === "case-converter") return "hello world";
    if (id === "markdown-editor") return "# Hello\n\nText.";
    if (id === "fancy-text-generator") return "Hello";
    if (id === "find-replace") return "cat cat";
    if (id === "diff-checker") return "a\nb";
    if (id === "regex-tester") return "abc 123";
    if (id === "hex-encoder") return "Hello";
    if (id === "html-entities") return "<b>Hi</b> & \"x\"";
    if (id === "html-formatter") return "<div><p>x</p></div>";
    if (id === "html-playground") return "console.log(1)";
    if (id === "sql-formatter") return "select a,b from t where a=1";
    if (id === "subnet-calculator") return "192.168.1.1/24";
    if (id === "timestamp-converter") return "1700000000";
    if (id === "url-parser") return "https://example.com/a?b=1";
    if (id === "user-agent") return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36";
    if (id === "xml-formatter") return "<a><b>1</b></a>";
    if (id === "yaml-formatter") return "a: 1\nb: [2, 3]";
    if (id === "cron-helper") return "0 9 * * 1-5";
    return "hello";
  })();
  const options: Record<string, unknown> = { ...alias.preset, ...(override.options ?? {}) };
  if (id === "diff-checker") options.second = "a\nc";
  if (id === "regex-tester" && alias.name !== "regex-library" && alias.name !== "regex-escape") options.pattern = "[a-z]+";
  if (id === "find-replace") { options.search = "cat"; options.replace = "dog"; }
  if (id === "http-client" || alias.name.startsWith("curl") || alias.name.startsWith("fetch") || alias.name.startsWith("axios") || alias.name.startsWith("httpie")) options.url = "https://example.com";
  if (alias.name === "json-path") options.path = "$.a";
  if (id === "json-studio" && alias.name === "json-diff") options.second = '{"a":2}';
  return { text, options };
}

function context(): ToolRunContext {
  return { signal: new AbortController().signal, onProgress: vi.fn() };
}

const entries = parseEntries();

describe("catalog alias coverage", () => {
  it("parses at least 31 impl ids and 100 aliases owned by text-data-dev", () => {
    expect(entries.length).toBeGreaterThanOrEqual(31);
    expect(entries.reduce((n, e) => n + e.aliases.length, 0)).toBeGreaterThan(100);
  });

  for (const entry of entries) {
    it(`runs every alias of ${entry.id}`, async () => {
      const implementation = await loadImplementation(entry.id);
      for (const alias of entry.aliases) {
        const result = await implementation(baseInput(entry.id, alias), context());
        const payload = result.text ?? result.html ?? result.json ?? result.preview?.data;
        expect(payload, `${entry.id} / ${alias.name} produced no result`).toBeDefined();
        expect(String(payload).length, `${entry.id} / ${alias.name} produced an empty result`).toBeGreaterThan(0);
      }
    });
  }
});
