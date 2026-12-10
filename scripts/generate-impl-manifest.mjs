// Generate typed loader manifests from feature modules.
// Run with: node scripts/generate-impl-manifest.mjs

import { readdir, readFile, mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { ALIAS_FAMILIES, readImplementationAliases } from "./impl-aliases.mjs";

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, "..");
const FEATURES_DIR = path.join(ROOT, "src", "features");
const CORE_DIR = path.join(ROOT, "src", "core");
const OUTPUT_DIR = process.env.CORE_MANIFEST_OUT ? path.resolve(process.env.CORE_MANIFEST_OUT) : CORE_DIR;

const IMPL_FILE = "impl-manifest.generated.ts";
const SURFACE_FILE = "surface-manifest.generated.ts";
const SKIP_DIRS = new Set(["helpers", "shared", "internal", "utils", "_shared", "node_modules"]);

// Implementations that require browser main-thread APIs (DOM canvas, Web Audio,
// MediaRecorder, navigator.mediaDevices, DOMParser, pdfjs nested worker, window/screen).
const DOM_DEPENDENT_IMPLS = [
  "app-icon-generator",
  "audio-converter",
  "audio-fade",
  "audio-inspector",
  "audio-joiner",
  "audio-pitch",
  "audio-spectrogram",
  "audio-speed",
  "audio-tempo",
  "audio-trimmer",
  "audio-volume",
  "barcode-generator",
  "browser-info",
  "docx-to-pdf",
  "ean-barcode",
  "extract-audio",
  "favicon-generator",
  "gif-frames",
  "gif-maker-media",
  "html-to-pdf",
  "image-to-ico",
  "instagram-post-image",
  "instagram-story-image",
  "keyboard-tester",
  "linkedin-banner-image",
  "linkedin-post-image",
  "markdown-to-pdf",
  "mute-video",
  "normalize-audio",
  "pdf-compare",
  "pdf-compress",
  "pdf-images",
  "pdf-presentation",
  "pdf-redact",
  "pdf-screenshot",
  "pdf-studio",
  "pdf-to-html",
  "pdf-to-images",
  "pdf-to-jpg",
  "pdf-to-png",
  "pdf-to-text",
  "pdf-to-webp",
  "pdf-unlock",
  "pdf-word-counter",
  "pptx-to-pdf",
  "profile-picture-maker",
  "qr-generator",
  "qr-scanner",
  "remove-silence",
  "reverse-audio",
  "screen-recorder",
  "social-image-maker",
  "social-image-resizer",
  "stereo-to-mono",
  "svg-inspector",
  "svg-optimizer",
  "svg-to-png",
  "svg-tools",
  "text-favicon",
  "text-to-pdf",
  "totp-generator",
  "upc-barcode",
  "user-agent",
  "vcard-qr",
  "video-compress",
  "video-converter",
  "video-crop",
  "video-frames",
  "video-inspector",
  "video-resize",
  "video-rotate",
  "video-speed",
  "video-thumbnails",
  "video-to-gif",
  "video-trim",
  "voice-recorder",
  "webcam-photo",
  "webcam-recorder",
  "wifi-qr",
  "x-header-image",
  "x-post-image",
  "youtube-banner-image",
  "youtube-thumbnail-image",
];

async function walk(dir) {
  let entries;
  try {
    entries = await readdir(dir, { withFileTypes: true });
  } catch {
    return [];
  }
  const files = [];
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name.startsWith(".") || SKIP_DIRS.has(entry.name)) continue;
      files.push(...await walk(full));
    } else if (entry.isFile()) {
      files.push(full);
    }
  }
  return files;
}

function isExcluded(relative, content, surface) {
  const segments = relative.split("/");
  if (segments.some((segment) => segment.startsWith("_") || SKIP_DIRS.has(segment))) return true;
  const base = segments.at(-1);
  if (base.startsWith("_") || base.endsWith(".d.ts")) return true;
  if (surface) return false;
  return !/\bexport\s+default\b|\bexport\s*\{[^}]*\bdefault\b/.test(content);
}

function importPath(file) {
  const absolute = path.isAbsolute(file) ? file : path.resolve(ROOT, file);
  const withoutExtension = absolute.replace(/\.(ts|tsx)$/, "");
  const relative = path.relative(CORE_DIR, withoutExtension).split(path.sep).join("/");
  return relative.startsWith(".") ? relative : `./${relative}`;
}

function checkDuplicates(map, kind) {
  const duplicates = [...map.entries()].filter(([, entries]) => entries.length > 1);
  if (!duplicates.length) return;
  for (const [id, entries] of duplicates) {
    console.error(`Duplicate ${kind} id "${id}": ${entries.join(", ")}`);
  }
  process.exitCode = 1;
  throw new Error(`${duplicates.length} duplicate ${kind} id(s). See the lines above.`);
}

async function main() {
  const allFiles = await walk(FEATURES_DIR);
  const impls = new Map();
  const surfaces = new Map();
  const mainThread = [];

  for (const file of allFiles.sort()) {
    const relative = path.relative(ROOT, file).split(path.sep).join("/");
    const base = path.basename(file);
    const isSurface = base.endsWith(".surface.tsx");
    if (!isSurface && !base.endsWith(".ts")) continue;
    if (!isSurface && base.endsWith(".tsx")) continue;
    if (isSurface && !base.endsWith(".tsx")) continue;

    let content;
    try {
      content = await readFile(file, "utf8");
    } catch {
      continue;
    }
    if (isExcluded(relative, content, isSurface)) continue;

    const id = isSurface ? base.slice(0, -".surface.tsx".length) : base.slice(0, -".ts".length);
    if (!id) continue;
    const map = isSurface ? surfaces : impls;
    if (!map.has(id)) map.set(id, []);
    map.get(id).push(relative);

    if (!isSurface && content.split(/\r?\n/).slice(0, 5).some((line) => line.includes("// @main-thread"))) {
      mainThread.push(id);
    }
  }
  const aliases = await readImplementationAliases();
  for (const id of DOM_DEPENDENT_IMPLS) {
    if (impls.has(id) || aliases.has(id)) mainThread.push(id);
  }

  checkDuplicates(impls, "implementation");
  checkDuplicates(surfaces, "surface");

  const familyLines = Object.entries(ALIAS_FAMILIES).map(([family, name]) =>
    `const load_${family} = () => import("../features/${family}/helpers/shared").then((module) => module.${name});`,
  );
  for (const id of aliases.keys()) {
    if (impls.has(id)) throw new Error(`Implementation alias "${id}" conflicts with ${impls.get(id).join(", ")}.`);
  }
  const implLines = [...impls.keys(), ...aliases.keys()].sort().map((id) => {
    const family = aliases.get(id);
    const load = family
      ? `dispatchAlias(${JSON.stringify(id)}, load_${family})`
      : `() => import(${JSON.stringify(importPath(impls.get(id)[0]))})`;
    return `  ${JSON.stringify(id)}: ${load},`;
  });
  const surfaceLines = [...surfaces.keys()].sort().map((id) =>
    `  ${JSON.stringify(id)}: () => import(${JSON.stringify(importPath(surfaces.get(id)[0]))}),`,
  );

  const implSource = [
    "// GENERATED FILE. Regenerate with: node scripts/generate-impl-manifest.mjs",
    '// Do not edit by hand. Source: src/features/**/*.ts and scripts/impl-aliases.json.',
    '',
    'import type { ToolImplementation } from "./types";',
    '',
    'type FamilyRun = (id: string, ...args: Parameters<ToolImplementation>) => ReturnType<ToolImplementation>;',
    'function dispatchAlias(id: string, load: () => Promise<FamilyRun>) {',
    '  let loaded: Promise<{ default: ToolImplementation }> | undefined;',
    '  return () => loaded ??= load().then((run) => ({',
    '    default: (...args: Parameters<ToolImplementation>) => run(id, ...args),',
    '  })).catch((error) => { loaded = undefined; throw error; });',
    '}',
    '',
    ...familyLines,
    '',
    "export const IMPL_LOADERS: Record<string, () => Promise<{ default: ToolImplementation }>> = {",
    ...implLines,
    "};",
    '',
    `export const MAIN_THREAD_IMPLS: readonly string[] = ${JSON.stringify([...new Set(mainThread)].sort(), null, 2)};`,
    '',
  ].join("\n");

  const surfaceSource = [
    "// GENERATED FILE. Regenerate with: node scripts/generate-impl-manifest.mjs",
    '// Do not edit by hand. Source: src/features/**/*.surface.tsx',
    '',
    'import type { FeatureSurface } from "./ui-contract";',
    '',
    "export const SURFACE_LOADERS: Record<string, () => Promise<{ default: FeatureSurface }>> = {",
    ...surfaceLines,
    "};",
    '',
  ].join("\n");

  await mkdir(OUTPUT_DIR, { recursive: true });
  await writeFile(path.join(OUTPUT_DIR, IMPL_FILE), implSource);
  await writeFile(path.join(OUTPUT_DIR, SURFACE_FILE), surfaceSource);
  console.log(`Generated ${impls.size + aliases.size} impl loaders (${mainThread.length} main-thread) and ${surfaces.size} surface loaders.`);
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : error);
  process.exitCode = 1;
});
