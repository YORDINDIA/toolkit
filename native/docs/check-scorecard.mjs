// Assert scorecard shape: 546 rows, valid statuses, no duplicates.
// Usage: node native/docs/check-scorecard.mjs [--release]
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dir = path.dirname(fileURLToPath(import.meta.url));
const wp = JSON.parse(await readFile(path.join(dir, "work-packages.json"), "utf8"));
const sc = JSON.parse(await readFile(path.join(dir, "scorecard.json"), "utf8"));

const expected = new Set(Object.values(wp.packages).flatMap((p) => p.slugs));
assert.equal(sc.rows.length, 546, `scorecard rows ${sc.rows.length}`);
assert.equal(new Set(sc.rows.map((r) => r.slug)).size, 546, "duplicate slugs");
for (const r of sc.rows) {
  assert(expected.has(r.slug), `unknown slug ${r.slug}`);
  assert(["verified", "unsupported", "untested"].includes(r.status), `${r.slug} bad status`);
  if (r.status === "unsupported") assert(r.reason, `${r.slug} unsupported without reason`);
  if (r.status === "verified") assert(Array.isArray(r.evidence) && r.evidence.length > 0, `${r.slug} verified without evidence`);
}
const counts = { verified: 0, unsupported: 0, untested: 0 };
for (const r of sc.rows) counts[r.status] += 1;
console.log(`scorecard ok: verified=${counts.verified} unsupported=${counts.unsupported} untested=${counts.untested}`);
if (process.argv.includes("--release")) {
  assert.equal(counts.untested, 0, "release gate: untested routes remain");
}
