// Generate native/docs/work-packages.json from the catalog baseline.
// Usage: node native/docs/generate-work-packages.mjs [--check]
import assert from "node:assert/strict";
import { readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const dir = path.dirname(fileURLToPath(import.meta.url));
const baseline = JSON.parse(await readFile(path.join(dir, "catalog-baseline.json"), "utf8"));
const ix = (n) => baseline.columns.indexOf(n);

const encoding = new Set("ascii-converter,ascii-table,base32-encoder,base64,base64-decode,binary-converter,code-point-converter,hex-decoder,hex-encoder,morse-code,number-base-converter,octal-converter,rot13,unicode-converter,unicode-inspector,url-cleaner,url-decoder,url-encoder,url-parser,html-decode,html-entities,query-string-builder,query-string-parser,utm-builder,utm-cleaner,mime-lookup,timestamp-converter,unix-timestamp,http-headers-reference,http-status".split(","));
const graphicsCore = new Set("image-compress,image-convert,image-resize,image-crop,image-rotate,image-flip,image-border,rounded-corners,circle-crop,image-split,image-combine,image-transform,batch-images,batch-resize,batch-convert,batch-compress,batch-rotate,batch-crop,contact-sheet,sprite-sheet-generator,screenshot-stitch-vertical,screenshot-stitch-horizontal,image-watermark,image-viewer,image-dimensions,image-metadata,image-compare,remove-metadata,remove-background,remove-white-background,signature-extractor,green-screen-remover,color-extractor,image-palette,image-to-base64,image-to-ascii,jpg-to-png,png-to-jpg,jpg-to-webp,png-to-webp,webp-to-jpg,webp-to-png,avif-to-jpg,avif-to-png,bmp-to-png,gif-to-png,image-to-ico,favicon-generator,app-icon-generator,svg-to-png,svg-tools,svg-inspector,svg-optimizer,gif-frames".split(","));
const graphicsFx = new Set("image-effects,image-filters,grayscale-image,sepia-filter,invert-image,duotone-generator,posterize-image,threshold-image,emboss-image,edge-detection,photo-to-sketch,halftone-generator,pixel-art-maker,pixelate-image,image-pixelate,image-redact,colorize-image,vignette-effect,film-grain,blur-image,sharpen-image,gamma-correction,hue-shift,solarize-image,image-color-blindness".split(","));
const pdfPages = new Set("pdf-merge,pdf-split,pdf-reorder,pdf-rotate,pdf-duplicate,pdf-reverse,pdf-delete-pages,pdf-delete-blank,pdf-extract-odd-even,pdf-extract,pdf-organizer,pdf-n-up,pdf-booklet,pdf-interleave,pdf-crop,pdf-resize,pdf-margins,pdf-compress,pdf-flatten,pdf-page-numbers,pdf-header-footer,pdf-add-date,pdf-bates,pdf-watermark,pdf-presentation,pdf-screenshot,pdf-to-images,pdf-to-jpg,pdf-to-png,pdf-to-webp,pdf-images,pdf-to-html".split(","));
const audio = new Set("audio-converter,audio-fade,audio-inspector,audio-joiner,audio-pitch,audio-spectrogram,audio-speed,audio-tempo,audio-trimmer,audio-volume,audio-waveform,binaural-beats,dtmf-generator,extract-audio,frequency-sweep,normalize-audio,remove-silence,reverse-audio,stereo-to-mono".split(","));

const waveOf = { "text-markdown": 1, encoding: 1, data: 1, "developer-code": 1, privacy: 1, utilities: 1, "business-social": 1, "graphics-core": 2, "graphics-effects": 2, "graphics-generators": 2, "pdf-pages": 2, "pdf-inspect": 2, audio: 3, video: 3, capture: 3, files: 3, "runtime-http": 3 };

function pkgFor(row) {
  const slug = row[ix("slug")], lane = row[ix("planningLane")], cat = row[ix("categories")][0];
  if (lane === "data") return "data";
  if (lane === "privacy") return "privacy";
  if (lane === "av") return audio.has(slug) ? "audio" : "video";
  if (lane === "capture") return "capture";
  if (lane === "files") return "files";
  if (lane === "runtime" || lane === "offline-code-text") return "runtime-http";
  if (lane === "document") return pdfPages.has(slug) ? "pdf-pages" : "pdf-inspect";
  if (lane === "graphics") return graphicsCore.has(slug) ? "graphics-core" : graphicsFx.has(slug) ? "graphics-effects" : "graphics-generators";
  if (lane === "compute") {
    if (cat === "text") return "text-markdown";
    if (cat === "developer") return encoding.has(slug) ? "encoding" : "developer-code";
    if (cat === "utilities") return "utilities";
    return "business-social";
  }
  throw new Error(`unclassified ${slug} lane=${lane} cat=${cat}`);
}

const packages = {};
for (const row of baseline.rows) {
  const p = pkgFor(row);
  (packages[p] ??= []).push(row[ix("slug")]);
}
for (const k of Object.keys(packages)) packages[k].sort();

const all = Object.values(packages).flat();
assert.equal(all.length, 546, `total ${all.length}`);
assert.equal(new Set(all).size, 546, "duplicate slug across packages");
const expected = { utilities: 73, "developer-code": 57, "graphics-generators": 55, "graphics-core": 54, "text-markdown": 50, data: 38, "pdf-pages": 32, encoding: 30, "pdf-inspect": 29, "business-social": 25, "graphics-effects": 24, privacy: 20, audio: 19, video: 13, "runtime-http": 12, files: 10, capture: 5 };
for (const [k, v] of Object.entries(expected)) assert.equal(packages[k]?.length, v, `${k} count drift`);

const out = { schema: 1, total: 546, packages: Object.fromEntries(Object.entries(packages).sort((a, b) => a[0].localeCompare(b[0])).map(([k, v]) => [k, { wave: waveOf[k], count: v.length, slugs: v }])) };
const encoded = JSON.stringify(out, null, 1) + "\n";
const file = path.join(dir, "work-packages.json");
if (process.argv.includes("--check")) {
  assert.equal(await readFile(file, "utf8"), encoded, "work-packages.json is stale");
  console.log("work-packages check ok: 546 slugs in 17 packages");
} else {
  await writeFile(file, encoded);
  console.log(`wrote ${file}: ${all.length} slugs in ${Object.keys(packages).length} packages`);
}
