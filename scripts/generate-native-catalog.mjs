// Generate the native catalog resource from the production registry.
// Usage: node scripts/generate-native-catalog.mjs [--check]
import assert from "node:assert/strict";
import { readFile, writeFile, mkdir } from "node:fs/promises";
import path from "node:path";
import { createHash } from "node:crypto";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const { TOOLS, CATEGORY_META } = await import(pathToFileURL(path.join(root, "src/core/registry.ts")));
const baseline = JSON.parse(await readFile(path.join(root, "native/docs/catalog-baseline.json"), "utf8"));

function detailsHash(t) {
  const contract = Object.fromEntries(["description", "accepts", "multiple", "preset", "options", "action", "hint"].map((k) => [k, t[k] ?? null]));
  return createHash("sha256").update(JSON.stringify(contract)).digest("hex");
}

const ix = (n) => baseline.columns.indexOf(n);
assert.equal(TOOLS.length, 546, `expected 546 tools, got ${TOOLS.length}`);
assert.equal(new Set(TOOLS.map((t) => t.id)).size, 546, "duplicate tool ids");
const bySlug = new Map(baseline.rows.map((r) => [r[ix("slug")], r]));
for (const t of TOOLS) {
  const row = bySlug.get(t.id);
  assert(row, `baseline missing slug ${t.id}`);
  assert.equal(row[ix("webImplementation")], t.impl, `${t.id} impl drift`);
  assert.equal(row[ix("webInput")], t.input, `${t.id} input drift`);
  assert.equal(row[ix("webPreview")], t.preview, `${t.id} preview drift`);
  assert.deepEqual(row[ix("webExports")], t.exports, `${t.id} exports drift`);
  assert.equal(row[ix("detailsSHA256")], detailsHash(t), `${t.id} details drift; refresh baseline intentionally`);
}
assert.equal(bySlug.size, 546, "baseline slug count drift");

const payload = { schema: 1, categories: CATEGORY_META, tools: TOOLS };
const encoded = JSON.stringify(payload) + "\n";
const out = path.join(root, "native/apple/Sources/ToolKitCore/Generated/catalog.v1.json");

if (process.argv.includes("--check")) {
  const current = await readFile(out, "utf8").catch(() => "");
  assert.equal(current, encoded, "catalog.v1.json is stale; run node scripts/generate-native-catalog.mjs");
  console.log(`catalog check ok: ${TOOLS.length} tools, ${CATEGORY_META.length} categories`);
} else {
  await mkdir(path.dirname(out), { recursive: true });
  await writeFile(out, encoded);
  console.log(`wrote ${out}: ${TOOLS.length} tools, ${encoded.length} bytes`);
}
