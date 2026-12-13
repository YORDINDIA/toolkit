// Generate native/docs/scorecard.json from work-packages.json.
// Statuses are lead-owned: update VERIFIED/UNSUPPORTED after reviewing worker
// reports and running package gates. Default status is untested.
import { readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dir = path.dirname(fileURLToPath(import.meta.url));
const wp = JSON.parse(await readFile(path.join(dir, "work-packages.json"), "utf8"));

const VERIFIED = new Set([
  "base64", "base64-decode", "url-encoder", "url-decoder", "html-entities",
  "word-counter", "character-counter", "line-counter", "remove-empty-lines",
]);
// slug -> reason code for honest unsupported routes. Keep empty unless a
// package gate proves a route cannot run natively.
const UNSUPPORTED = new Map();

const rows = [];
for (const [pkg, info] of Object.entries(wp.packages)) {
  for (const slug of info.slugs) {
    if (UNSUPPORTED.has(slug)) {
      rows.push({ slug, package: pkg, wave: info.wave, status: "unsupported", reason: UNSUPPORTED.get(slug), evidence: [] });
    } else if (VERIFIED.has(slug)) {
      rows.push({ slug, package: pkg, wave: info.wave, status: "verified", evidence: ["swift test: CatalogTests/LocalToolTests", "xcodebuild UITests ToolFlowTests (base64)"] });
    } else {
      rows.push({ slug, package: pkg, wave: info.wave, status: "untested", evidence: [] });
    }
  }
}
rows.sort((a, b) => a.slug.localeCompare(b.slug));
const counts = { verified: 0, unsupported: 0, untested: 0 };
for (const r of rows) counts[r.status] += 1;

const out = { schema: 1, total: rows.length, counts, rows };
await writeFile(path.join(dir, "scorecard.json"), JSON.stringify(out, null, 1) + "\n");
console.log(`scorecard: ${rows.length} rows verified=${counts.verified} unsupported=${counts.unsupported} untested=${counts.untested}`);
