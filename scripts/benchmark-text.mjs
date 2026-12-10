import assert from "node:assert/strict";
import { pathToFileURL } from "node:url";
import path from "node:path";
import { runTextAlias as next } from "../src/features/text/helpers/shared.ts";

const baseline = process.argv[2];
if (!baseline || !global.gc) {
  console.error("Usage: node --expose-gc scripts/benchmark-text.mjs <baseline-worktree> [case substring]");
  process.exit(2);
}
const baselineModule = pathToFileURL(path.resolve(baseline, "src/features/text/helpers/shared.ts"));
const { runTextAlias: base } = await import(baselineModule.href);

const line = (index) => "Chapter line " + index;
const lines = Array.from({ length: 2000 }, (_, i) => line(i));
const join = (lines) => lines.join("\n");
const word = (n) => {
  let value = "";
  do {
    value = String.fromCharCode(97 + (n % 26)) + value;
    n = Math.floor(n / 26) - 1;
  } while (n >= 0);
  return "word" + value;
};
const double = (n) => Array.from({ length: n }, (_, i) => word(i) + " " + word(i)).join(" ");
const cases = [
  ["identical 2000", "text-diff", { text: join(lines), options: { second: join(lines) } }],
  ["late edit 2000", "text-diff", { text: join(lines), options: { second: join([...lines.slice(0, 1900), ...lines.slice(1900).map((line) => line.replace("line", "edited"))]) } }],
  ["early edit 2000", "text-diff", { text: join(lines), options: { second: join(["Revised", ...lines.slice(1)]) } }],
  ["typical 50", "text-diff", { text: join(lines.slice(0, 50)), options: { second: join([...lines.slice(0, 25), "Revised", ...lines.slice(26, 50)]) } }],
  ["200 doubles", "duplicate-word-finder", { text: double(200) }],
  ["10,000 doubles", "duplicate-word-finder", { text: double(10000) }],
  ["50,000 doubles", "duplicate-word-finder", { text: double(50000) }],
];
const ctx = { signal: new AbortController().signal };
function quantile(values, q) { return values.sort((a, b) => a - b)[Math.floor((values.length - 1) * q)]; }
for (const [label, tool, data] of cases.filter(([label]) => label.includes(process.argv[3] ?? ""))) {
  assert.deepEqual(await next(tool, data, ctx), await base(tool, data, ctx));
  const n = label.startsWith("50,000") ? 7 : 15;
  const left = [];
  const right = [];
  for (let i = 0; i < n + 3; i++) {
    for (const [run, set] of (i % 2 ? [[base, left], [next, right]] : [[next, right], [base, left]])) {
      global.gc();
      const begin = performance.now();
      await run(tool, data, ctx);
      const elapsed = performance.now() - begin;
      if (i >= 3) set.push(elapsed);
    }
  }
  const x = quantile(left, 0.5), y = quantile(right, 0.5);
  console.log(JSON.stringify({ label, n, before: x, after: y, speedup: x / y, p90Before: quantile(left, 0.9), p90After: quantile(right, 0.9) }));
}
