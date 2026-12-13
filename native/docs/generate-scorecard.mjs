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
  // business-social (25): BusinessSocialTests green in isolation, lead-verified.
  "bill-generator", "break-even-calculator", "caption-formatter", "commission-calculator",
  "conversion-rate", "cpc-calculator", "cpm-calculator", "credit-note", "ctr-calculator",
  "expense-report", "hashtag-formatter", "invoice-generator", "invoice-hours",
  "line-break-formatter", "markup-calculator", "packing-slip", "profit-margin",
  "proforma-invoice", "purchase-order", "quote-generator", "receipt-generator",
  "revenue-calculator", "roas-calculator", "social-character-counter", "thread-splitter",
]);
const PACKAGE_EVIDENCE = {
  "business-social": ["swift test BusinessSocialTests 20/20 (lead isolated rerun)"],
  utilities: ["swift test UtilitiesTests 10/10 incl factory 73-slug key-set (lead isolated rerun)"],
  privacy: ["swift test PrivacyTests 18/18 incl factory 20-slug key-set + envelope KAT (lead isolated rerun)"],
  data: ["swift test DataPkgTests 43/43 incl factory 38-slug key-set + web goldens (lead isolated rerun)"],
  "developer-code": ["swift test DeveloperCodeTests 32/32 incl factory 57-slug key-set + web cross-checks (lead isolated rerun)"],
  "graphics-effects": ["swift test GraphicsEffectsTests 41/41 incl factory 24-slug key-set (lead isolated rerun)"],
  "pdf-pages": ["swift test PdfPagesTests 40/40 incl factory 32-slug key-set (lead isolated rerun)"],
  "runtime-http": ["swift test RuntimeHttpTests 27/27 incl factory 12-slug key-set + stub-transport http-client (lead isolated rerun)"],
  "graphics-core": ["swift test GraphicsCoreTests 23/23 incl factory 54-slug key-set (lead isolated rerun); webp/gif encode presets throw typed unsupported"],
  audio: ["swift test AudioTests 28/28 incl factory 19-slug key-set (lead isolated rerun)"],
};
// Packages whose entire slug set is verified by a factory key-set test.
const FULLY_VERIFIED_PACKAGES = new Set(["utilities", "privacy", "data", "developer-code", "graphics-effects", "pdf-pages", "runtime-http", "graphics-core", "audio"]);
// slug -> reason code for honest unsupported routes. Keep empty unless a
// package gate proves a route cannot run natively.
const UNSUPPORTED = new Map([
  ["pdf-to-webp", "codec: WebP encoding unavailable in native ImageIO (native/docs/probes.md); engine throws unsupported with PNG/JPEG guidance"],
  ["jpg-to-webp", "codec: WebP encoding unavailable in native ImageIO (probe: org.webmproject.webp absent from CGImageDestinationCopyTypeIdentifiers)"],
  ["png-to-webp", "codec: WebP encoding unavailable in native ImageIO (probe: org.webmproject.webp absent from CGImageDestinationCopyTypeIdentifiers)"],
  ["svg-to-png", "codec: no SVG rasterizer in iOS SDK; macOS NSImage path only, iOS branch throws typed unsupported"],
]);

const rows = [];
for (const [pkg, info] of Object.entries(wp.packages)) {
  for (const slug of info.slugs) {
    if (UNSUPPORTED.has(slug)) {
      rows.push({ slug, package: pkg, wave: info.wave, status: "unsupported", reason: UNSUPPORTED.get(slug), evidence: [] });
    } else if (VERIFIED.has(slug) || FULLY_VERIFIED_PACKAGES.has(pkg)) {
      rows.push({ slug, package: pkg, wave: info.wave, status: "verified", evidence: PACKAGE_EVIDENCE[pkg] ?? ["swift test: CatalogTests/LocalToolTests", "xcodebuild UITests ToolFlowTests (base64)"] });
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
