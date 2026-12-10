// Catalog validation and reproducible registry generation.
// Run: node scripts/validate-catalog.mjs
// Regenerate: node scripts/validate-catalog.mjs --generate
// The registry is the single source of truth for feature impl ids.

import { readFile, writeFile, readdir, stat } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { readImplementationAliases } from "./impl-aliases.mjs";

const REGISTRY_URL = new URL("../src/core/registry.ts", import.meta.url);
const IMPL_MAP_URL = new URL("../reports/impl-map.md", import.meta.url);
const CATALOG_URL = new URL("../src/sourceCatalog.json", import.meta.url);
const RESEARCH_URL = new URL("../reports/jellykit-research.md", import.meta.url);

export const CATEGORY_IDS = [
  "images", "pdf", "data", "developer", "text", "design",
  "career", "files", "utilities", "business", "social", "security", "media",
];

// Display counts from reports/jellykit-research.md. Career is a sponsor-only
// page with no tool records, so its count is 0 by task contract.
export const RESEARCH_COUNTS = {
  images: 99, pdf: 61, data: 38, developer: 134, text: 68, design: 45,
  career: 0, files: 17, utilities: 90, business: 32, social: 33,
  security: 36, media: 41,
};

const LABELS = {
  images: "Images", pdf: "PDF", data: "Data", developer: "Developer",
  text: "Text", design: "Design", career: "Career", files: "Files",
  utilities: "Utilities", business: "Business", social: "Social",
  security: "Security", media: "Media",
};

const META = {
  images: ["Edit, convert, and optimise images locally.", "coral", "#FFF1EB"],
  pdf: ["Merge, split, organise, sign, and inspect PDFs.", "rose", "#FDECEF"],
  data: ["Explore, clean, chart, and convert structured data.", "cyan", "#E5F5F5"],
  developer: ["Format, encode, decode, test, and generate code.", "blue", "#E9F1FD"],
  text: ["Write, clean, count, and transform text.", "violet", "#F1ECFD"],
  design: ["Build colour, type, CSS, SVG, and layout assets.", "amber", "#FBF1DF"],
  career: ["Career resources and sponsor information.", "slate", "#EFEEEB"],
  files: ["Inspect, archive, compare, and analyse files.", "slate", "#ECEFEF"],
  utilities: ["Convert units and solve everyday calculations.", "green", "#E7F4EB"],
  business: ["Create documents and understand the numbers.", "orange", "#FDF0E5"],
  social: ["Prepare posts, captions, and platform assets.", "pink", "#FDECF4"],
  security: ["Generate, inspect, and protect secrets locally.", "red", "#FBEAE8"],
  media: ["Inspect, trim, and transform audio and video.", "indigo", "#EBEAFB"],
};

const F = (impl, slugs, mode = "none", opts = null, owner = null) => ({
  impl, slugs: slugs.trim().split(/\s+/), mode, opts, owner,
});

// Each family produces one feature module. Aliases are selected by `preset`.
// Family ids are kebab-case and are almost always a research slug.
const FAMILIES = [
  // Images and design -----------------------------------------------------
  F("photo-editor", "photo-editor"),
  F("screenshot-studio", "screenshot-studio"),
  F("image-compress", "image-compress image-optimizer batch-compress", "compress", "imageCompress"),
  F("image-convert", "image-convert jpg-to-png png-to-jpg jpg-to-webp png-to-webp webp-to-jpg webp-to-png avif-to-jpg avif-to-png bmp-to-png gif-to-png batch-convert", "imageConvert", "imageConvert"),
  F("image-resize", "image-resize batch-resize", "batch", "imageResize"),
  F("image-crop", "image-crop batch-crop", "batch", "imageCrop"),
  F("image-rotate", "image-rotate image-flip batch-rotate image-transform", "rotate", "imageRotate"),
  F("image-redact", "image-redact"),
  F("pixelate-image", "image-pixelate pixel-art-maker", "pixelate", "imageEffects"),
  F("image-split", "image-split"),
  F("image-combine", "image-combine screenshot-stitch-vertical screenshot-stitch-horizontal", "combine"),
  F("contact-sheet", "contact-sheet"),
  F("image-palette", "color-extractor image-palette", "palette", null),
  F("image-dimensions", "image-dimensions"),
  F("image-compare", "image-compare"),
  F("image-watermark", "image-watermark add-text-to-image", "watermark", "text"),
  F("image-effects", "image-filters image-effects grayscale-image sepia-filter invert-image duotone-generator posterize-image threshold-image emboss-image edge-detection photo-to-sketch halftone-generator colorize-image vignette-effect film-grain blur-image sharpen-image gamma-correction hue-shift solarize-image", "imageEffects", "imageEffects"),
  F("image-border", "image-border rounded-corners circle-crop", "frame"),
  F("image-color-blindness", "image-color-blindness color-blindness-simulator", "colorBlind"),
  F("image-viewer", "image-viewer"),
  F("browser-mockup", "browser-mockup macos-window-frame windows-window-frame phone-mockup laptop-mockup", "mockup"),
  F("favicon-generator", "favicon-generator text-favicon image-to-ico app-icon-generator", "favicon"),
  F("remove-background", "remove-background remove-white-background signature-extractor green-screen-remover", "bgRemove"),
  F("meme-generator", "meme-generator add-caption", "watermark"),
  F("sprite-sheet-generator", "sprite-sheet-generator"),
  F("placeholder-image", "placeholder-image"),
  F("image-to-base64", "image-to-base64", null, null),
  F("batch-images", "batch-images"),
  F("images-to-pdf", "images-to-pdf", null, null, "pdf-files-security"),
  F("gif-maker", "gif-maker gif-frames", "gif", null, "images-design"),
  F("gif-maker-media", "gif-maker-media video-to-gif", "gif", null, "media-utils-business-social"),
  F("webcam-photo", "webcam-photo"),
  F("svg-tools", "svg-tools svg-optimizer svg-inspector svg-to-png", "svg"),
  F("background-generator", "background-generator mesh-gradient-generator pattern-generator css-pattern-generator noise-texture-generator css-noise-generator gradient-generator", "bgGen"),
  F("color-tools", "color-tools palette-generator", "color", "color"),
  F("contrast-checker", "contrast-checker"),
  F("css-shadow", "css-shadow border-radius type-scale text-shadow-generator glassmorphism-generator neumorphism-generator neo-brutalism-generator css-button-generator css-blob-generator spacing-calculator responsive-font-calculator", "cssGen", "codeGen"),
  F("font-pairing", "font-pairing font-inspector", "font"),
  F("px-to-rem", "px-to-rem clamp-generator viewport-calculator grid-calculator golden-ratio number-base-converter aspect-ratio dpi-calculator resolution-calculator", "layout", "layout", "images-design"),
  F("code-to-image", "code-to-image og-image-maker", "codeImage", "codeGen", "images-design"),
  F("image-metadata", "image-metadata", null, null, "images-design"),
  F("remove-metadata", "remove-metadata", null, null, "images-design"),
  F("image-to-ascii", "image-to-ascii", null, null, "images-design"),

  // PDF -------------------------------------------------------------------
  F("pdf-studio", "pdf-studio pdf-editor pdf-viewer pdf-organizer pdf-flatten", "pdfMode"),
  F("pdf-compress", "pdf-compress"),
  F("pdf-merge", "pdf-merge pdf-interleave pdf-n-up pdf-booklet", "pdfMode", "pdfMerge"),
  F("pdf-split", "pdf-split pdf-extract pdf-delete-pages pdf-reorder pdf-rotate pdf-duplicate pdf-reverse pdf-delete-blank pdf-extract-odd-even pdf-crop pdf-resize pdf-margins", "pdfMode", "pdfSplit"),
  F("pdf-unlock", "pdf-unlock pdf-protect pdf-change-password pdf-restrict", "pdfMode"),
  F("pdf-redact", "pdf-redact"),
  F("pdf-annotate", "pdf-annotate pdf-sign pdf-watermark pdf-page-numbers pdf-header-footer pdf-add-date pdf-bates", "pdfMode"),
  F("pdf-to-images", "pdf-to-images pdf-to-jpg pdf-to-png pdf-to-webp pdf-images pdf-screenshot", "pdfFormat"),
  F("pdf-to-text", "pdf-to-text pdf-word-counter pdf-to-html", "pdfMode", "text"),
  F("pdf-inspector", "pdf-inspector pdf-remove-metadata pdf-size-analyzer pdf-structure pdf-page-counter pdf-page-dimensions pdf-version pdf-fonts pdf-attachments pdf-color-space", "pdfMode"),
  F("pdf-compare", "pdf-compare"),
  F("pdf-presentation", "pdf-presentation"),
  F("text-to-pdf", "text-to-pdf markdown-to-pdf docx-to-pdf pptx-to-pdf html-to-pdf", "docToPdf", "text", "pdf-files-security"),

  // Files and security ----------------------------------------------------
  F("zip-tool", "zip-tool zip-create zip-browser", "zip", "zip"),
  F("file-inspector", "file-inspector file-type-detector folder-inspector file-size-analyzer duplicate-files file-compare hex-viewer", "fileTool", null, "pdf-files-security"),
  F("batch-rename", "batch-rename"),
  F("encrypt-file", "encrypt-file decrypt-file", "crypto", "text"),
  F("password-generator", "password-generator passphrase-generator random-string secret-generator random-hex random-base64 pin-generator", "password", "password", "pdf-files-security"),
  F("hash-generator", "hash-generator file-hash", "hash", "hash", "pdf-files-security"),
  F("uuid-generator", "uuid-generator nanoid-generator", "id"),
  F("text-redactor", "text-redactor", null, "text"),
  F("jwt-decoder", "jwt-decoder jwt-generator jwt-inspect", "jwt", "text"),
  F("exif-viewer", "exif-viewer exif-remover", "exif", null, "pdf-files-security"),
  F("encrypt-text", "encrypt-text decrypt-text", "crypto", "text"),
  F("key-pair-generator", "key-pair-generator ssh-key-generator rsa-key-generator", "keyPair"),
  F("totp-generator", "totp-generator"),

  // Data, text, and developer ---------------------------------------------
  F("csv-studio", "csv-studio csv-analyzer csv-cleaner csv-chart csv-duplicates csv-missing csv-split-column csv-merge-columns csv-sort-filter csv-to-json json-to-csv tsv-to-csv csv-to-tsv csv-delimiter-converter csv-validator csv-formatter csv-to-sql json-to-sql", "csv", "csvStudio"),
  F("json-studio", "json-studio json-formatter json-validator json-viewer json-schema json-diff json-minifier json-sort-keys json-flatten json-unflatten json-escape json-unescape json-path json-to-typescript yaml-json", "json", "jsonStudio"),
  F("statistics-calculator", "statistics-calculator standard-deviation percentile-calculator average-calculator weighted-average", "stats", null, "text-data-dev"),
  F("mock-data-generator", "mock-data-generator mock-json mock-csv", "mock"),
  F("regex-tester", "regex-tester regex-library regex-escape regex-splitter regex-match-extractor", "regex", "regex"),
  F("diff-checker", "diff-checker text-diff markdown-diff", "diff"),
  F("base64", "base64 base64-decode", "base64", "base64"),
  F("url-parser", "url-parser url-encoder url-decoder url-cleaner utm-cleaner query-string-builder query-string-parser utm-builder", "url", "urlTool"),
  F("html-entities", "html-entities html-decode strip-html-tags smart-quotes", "codec"),
  F("hex-encoder", "hex-encoder hex-decoder binary-converter ascii-converter octal-converter unicode-converter code-point-converter base32-encoder rot13 morse-code unicode-inspector ascii-table whitespace-visualizer", "codec"),
  F("sql-formatter", "sql-formatter sql-minifier sql-insert-generator sql-in-clause", "sql", "codeGen"),
  F("yaml-formatter", "yaml-formatter", "codec"),
  F("xml-formatter", "xml-formatter xml-validator", "codec"),
  F("cron-helper", "cron-helper"),
  F("http-status", "http-status http-headers-reference mime-lookup git-commands semver-calculator semver-parser github-url-parser", "reference"),
  F("user-agent", "user-agent browser-info keyboard-tester", "browser"),
  F("http-client", "http-client curl-converter curl-generator fetch-generator axios-generator httpie-generator", "http", "request"),
  F("gitignore-generator", "gitignore-generator conventional-commit git-branch-name", "git"),
  F("subnet-calculator", "subnet-calculator cidr-splitter ip-range-to-cidr ipv6-calculator ip-converter chmod-calculator", "network"),
  F("html-formatter", "html-formatter html-minifier css-formatter css-minifier", "codeFormat", "codeFormat"),
  F("html-playground", "html-playground css-playground javascript-playground", "playground", "codeGen"),
  F("timestamp-converter", "timestamp-converter unix-timestamp", "timestamp"),
  F("timezone-converter", "timezone-converter", null, "dateTime", "text-data-dev"),
  F("case-converter", "case-converter camel-case pascal-case snake-case kebab-case slug-generator constant-case dot-case path-case lowercase uppercase title-case sentence-case", "case"),
  F("text-analyzer", "text-analyzer word-counter character-counter reading-time sentence-counter paragraph-counter line-counter duplicate-word-finder repeated-phrase-finder social-character-counter", "focus", "textAnalyzer", "text-data-dev"),
  F("text-cleaner", "text-cleaner remove-duplicate-lines sort-lines reverse-lines remove-empty-lines shuffle-lines line-numbers trim-whitespace remove-extra-spaces", "lines", "textLines"),
  F("extract-urls", "extract-urls extract-emails extract-hashtags extract-mentions extract-numbers extract-phone-numbers markdown-link-extractor", "extract"),
  F("find-replace", "find-replace", "findReplace", "findReplace"),
  F("lorem-ipsum", "lorem-ipsum"),
  F("markdown-editor", "markdown-editor markdown-preview markdown-to-html html-to-markdown markdown-toc markdown-formatter", "markdown", null),
  F("fancy-text-generator", "fancy-text-generator bold-text-generator italic-text-generator cursive-text-generator strikethrough-text upside-down-text small-caps-text bubble-text fancy-to-plain-text", "fancy"),

  // Utilities, business, social, and media --------------------------------
  F("compound-interest", "compound-interest percentage-calculator percentage-change ratio-calculator cagr-calculator loan-calculator emi-calculator discount-calculator tip-calculator simple-interest sip-calculator inflation-calculator savings-goal rule-of-72 unit-price vat-calculator profit-margin markup-calculator break-even-calculator revenue-calculator commission-calculator roas-calculator conversion-rate ctr-calculator cpm-calculator cpc-calculator salary-calculator roi-calculator freelance-rate-calculator split-bill fuel-cost-calculator electricity-cost-calculator mortgage-calculator proportion-calculator", "finance", "finance"),
  F("unit-converter", "unit-converter length-converter weight-converter temperature-converter speed-converter area-converter volume-converter bytes-converter", "unit", "unit"),
  F("scientific-calculator", "scientific-calculator prime-checker gcd-lcm factorial-calculator exponent-calculator logarithm-calculator modulo-calculator quadratic-solver fraction-calculator roman-numerals number-to-words amount-in-words", "number"),
  F("time-calculator", "time-calculator date-difference week-number iso-8601-formatter relative-time countdown-timer duration-calculator working-days add-days world-clock", "dateTime", "dateTime"),
  F("random-number", "random-number random-color random-name random-picker dice-roller", "random", "random"),
  F("stopwatch", "stopwatch timer pomodoro-timer", "timer"),
  F("bmi-calculator", "bmi-calculator calorie-calculator age-calculator pace-calculator", "health"),
  F("qr-generator", "qr-generator wifi-qr vcard-qr qr-scanner", "qr", "qr"),
  F("barcode-generator", "barcode-generator ean-barcode upc-barcode", "barcode"),
  F("tone-generator", "tone-generator noise-generator frequency-sweep binaural-beats dtmf-generator metronome", "tone"),
  F("invoice-generator", "invoice-generator receipt-generator quote-generator bill-generator expense-report packing-slip invoice-hours purchase-order proforma-invoice credit-note", "document", "docGen"),
  F("audio-inspector", "audio-inspector audio-waveform audio-spectrogram", "audio"),
  F("audio-trimmer", "audio-trimmer audio-volume audio-fade audio-speed audio-tempo audio-pitch reverse-audio normalize-audio remove-silence stereo-to-mono audio-converter audio-joiner", "audio", "audioEdit"),
  F("video-inspector", "video-inspector video-frames video-thumbnails video-trim video-crop video-compress video-resize mute-video video-rotate video-speed video-converter extract-audio", "video", "videoEdit"),
  F("screen-recorder", "screen-recorder webcam-recorder voice-recorder", "recorder"),
  F("social-image-maker", "social-image-maker social-image-resizer instagram-post-image instagram-story-image x-post-image x-header-image linkedin-post-image linkedin-banner-image youtube-thumbnail-image youtube-banner-image profile-picture-maker", "socialImage", "socialImage"),
  F("caption-formatter", "caption-formatter line-break-formatter hashtag-formatter thread-splitter", "socialText", "text"),
];

const CASE = {
  "case-converter": "auto", "camel-case": "camel", "pascal-case": "pascal",
  "snake-case": "snake", "kebab-case": "kebab", "slug-generator": "slug",
  "constant-case": "constant", "dot-case": "dot", "path-case": "path",
  lowercase: "lower", uppercase: "upper", "title-case": "title", "sentence-case": "sentence",
};
const FOCUS = {
  "text-analyzer": "all", "word-counter": "words", "character-counter": "characters",
  "reading-time": "reading", "sentence-counter": "sentences",
  "paragraph-counter": "paragraphs", "line-counter": "lines",
  "duplicate-word-finder": "duplicates", "repeated-phrase-finder": "phrases",
  "social-character-counter": "social",
};
const PASSWORD = {
  "password-generator": "password", "passphrase-generator": "passphrase",
  "random-string": "string", "secret-generator": "secret", "random-hex": "hex",
  "random-base64": "base64", "pin-generator": "pin",
};
const EXIF = {
  "exif-viewer": "view", "exif-remover": "remove", "image-metadata": "view", "remove-metadata": "remove",
};
const KEYPAIR = { "key-pair-generator": "generic", "ssh-key-generator": "ssh", "rsa-key-generator": "rsa" };
const ZIP = { "zip-tool": "extract", "zip-create": "create", "zip-browser": "browse" };
const FAVICON = { "favicon-generator": "logo", "text-favicon": "text", "image-to-ico": "file", "app-icon-generator": "app" };
const BG_REMOVE = {
  "remove-background": "plain", "remove-white-background": "white",
  "signature-extractor": "signature", "green-screen-remover": "green",
};
const SVG_MODE = { "svg-tools": "view", "svg-optimizer": "optimize", "svg-inspector": "inspect", "svg-to-png": "rasterize" };
const GIF = { "gif-maker": "images", "gif-maker-media": "images", "gif-frames": "frames", "video-to-gif": "video" };
const TIMER = { stopwatch: "stopwatch", timer: "timer", "pomodoro-timer": "pomodoro" };
const QR = { "qr-generator": "text", "wifi-qr": "wifi-qr", "vcard-qr": "vcard-qr", "qr-scanner": "qr-scanner" };
const BARCODE = { "barcode-generator": "code128", "ean-barcode": "ean13", "upc-barcode": "upca" };
const LANG = {
  "html-formatter": "html", "html-minifier": "html", "css-formatter": "css",
  "css-minifier": "css", "html-playground": "html", "css-playground": "css",
  "javascript-playground": "javascript", "sql-formatter": "sql", "sql-minifier": "sql",
};
const CSV_VIEW = {
  "csv-studio": "table", "csv-analyzer": "columns", "csv-cleaner": "clean",
  "csv-chart": "chart", "csv-duplicates": "duplicates", "csv-missing": "missing",
  "csv-split-column": "split", "csv-merge-columns": "merge", "csv-sort-filter": "sort",
  "csv-to-json": "json", "json-to-csv": "from-json", "tsv-to-csv": "from-tsv",
  "csv-to-tsv": "tsv", "csv-delimiter-converter": "delimiter", "csv-validator": "validate",
  "csv-formatter": "format", "csv-to-sql": "sql", "json-to-sql": "sql",
};
const JSON_VIEW = {
  "json-studio": "raw", "json-formatter": "raw", "json-validator": "validate",
  "json-viewer": "tree", "json-schema": "schema", "json-diff": "diff",
  "json-minifier": "minify", "json-sort-keys": "sort", "json-flatten": "flatten",
  "json-unflatten": "unflatten", "json-escape": "escape", "json-unescape": "unescape",
  "json-path": "path", "json-to-typescript": "typescript", "yaml-json": "yaml",
};
const MOCK = { "mock-data-generator": "json", "mock-json": "json", "mock-csv": "csv" };
const FRAME = { "image-border": "border", "rounded-corners": "rounded", "circle-crop": "circle" };
const COLOR_BLIND = { "image-color-blindness": "image", "color-blindness-simulator": "palette" };
const PALETTE = { "color-extractor": "colors", "image-palette": "css" };
const COMBINE = {
  "image-combine": "grid", "screenshot-stitch-vertical": "vertical", "screenshot-stitch-horizontal": "horizontal",
};
const ROTATE = {
  "image-rotate": "rotate", "image-flip": "flip", "batch-rotate": "batch-rotate", "image-transform": "transform",
};
const WATERMARK = { "image-watermark": "stamp", "add-text-to-image": "text", "meme-generator": "meme", "add-caption": "caption" };
const FONT = { "font-pairing": "pairing", "font-inspector": "preview" };
const HASH = { "hash-generator": "text", "file-hash": "file" };
const CIPHER = { "encrypt-text": "encrypt", "decrypt-text": "decrypt", "encrypt-file": "encrypt", "decrypt-file": "decrypt" };
const BASE64_MODE = { base64: "encode", "base64-decode": "decode", "image-to-base64": "image" };

function presetFor(mode, slug) {
  switch (mode) {
    case "compress":
      if (slug === "image-optimizer") return { format: "webp", optimize: true };
      if (slug === "batch-compress") return { batch: true };
      return undefined;
    case "imageConvert": {
      if (slug === "image-convert") return undefined;
      if (slug === "batch-convert") return { batch: true };
      const m = slug.match(/^(.+)-to-(.+)$/);
      return m ? { from: m[1], to: m[2] } : { batch: true };
    }
    case "batch": return slug === slug.replace(/^batch-/, "") ? undefined : { batch: true };
    case "rotate": return { mode: ROTATE[slug] ?? "rotate", batch: slug.startsWith("batch") || slug === "image-transform" };
    case "pixelate": return { scope: slug === "image-pixelate" ? "selection" : "full" };
    case "combine": return { axis: COMBINE[slug] ?? "grid" };
    case "palette": return { mode: PALETTE[slug] ?? "colors" };
    case "imageEffects": return { effect: slug === "image-effects" ? "grayscale" : slug };
    case "frame": return { shape: FRAME[slug] ?? "border" };
    case "colorBlind": return { mode: COLOR_BLIND[slug] ?? "image" };
    case "mockup": return { frame: slug };
    case "favicon": return { source: FAVICON[slug] ?? "logo" };
    case "bgRemove": return { mode: BG_REMOVE[slug] ?? "plain" };
    case "watermark": return { mode: WATERMARK[slug] ?? "stamp" };
    case "svg": return { mode: SVG_MODE[slug] ?? "view" };
    case "bgGen": return { mode: slug };
    case "color": return { mode: slug === "color-tools" ? "picker" : "palette" };
    case "cssGen": return { mode: slug };
    case "font": return { mode: FONT[slug] ?? "preview" };
    case "layout": return { mode: slug };
    case "codeImage": return { source: slug === "og-image-maker" ? "og" : "code" };
    case "pdfMode": return { mode: slug.replace(/^pdf-/, "") };
    case "pdfFormat": return { format: slug === "pdf-images" ? "images" : slug === "pdf-to-images" ? "png" : slug.replace(/^pdf-to-/, "") };
    case "docToPdf": return { source: slug.replace(/-to-pdf$/, "") };
    case "zip": return { tab: ZIP[slug] ?? "extract" };
    case "fileTool": return { mode: slug };
    case "crypto": return { mode: CIPHER[slug] ?? "encrypt" };
    case "password": return { mode: PASSWORD[slug] ?? "password" };
    case "findReplace": return { op: "find-replace" };
    case "hash": return { source: HASH[slug] ?? "text" };
    case "id": return { kind: slug === "uuid-generator" ? "uuid" : "nanoid" };
    case "jwt": return { mode: slug.replace(/^jwt-/, "") };
    case "exif": return { mode: EXIF[slug] ?? "view" };
    case "keyPair": return { kind: KEYPAIR[slug] ?? "generic" };
    case "csv": return { view: CSV_VIEW[slug] ?? slug };
    case "json": return { view: JSON_VIEW[slug] ?? slug };
    case "stats": return { mode: slug };
    case "mock": return { format: MOCK[slug] ?? "json" };
    case "regex": return { mode: slug };
    case "diff": return { mode: slug };
    case "base64": return { mode: BASE64_MODE[slug] ?? "encode" };
    case "url": return { mode: slug };
    case "codec": return { mode: slug };
    case "sql": return { mode: slug };
    case "reference": return { kind: slug };
    case "browser": return { mode: slug };
    case "http": return { target: slug };
    case "git": return { mode: slug };
    case "network": return { mode: slug };
    case "codeFormat": return { language: LANG[slug] ?? "text", mode: slug.includes("minifier") ? "minify" : "format" };
    case "playground": return { language: LANG[slug] ?? "html" };
    case "timestamp": return { mode: slug };
    case "case": return { case: CASE[slug] ?? "auto" };
    case "focus": return { focus: FOCUS[slug] ?? "all" };
    case "lines": return { op: slug };
    case "extract": return { kind: slug };
    case "markdown": return { mode: slug };
    case "fancy": return { style: slug };
    case "finance": return { mode: slug };
    case "unit": return slug === "unit-converter" ? undefined : { kind: slug };
    case "number": return { mode: slug };
    case "dateTime": return { mode: slug };
    case "random": return { mode: slug };
    case "timer": return { mode: TIMER[slug] ?? "timer" };
    case "health": return { mode: slug };
    case "qr": return slug === "qr-generator" ? undefined : { kind: QR[slug] ?? slug };
    case "barcode": return { format: BARCODE[slug] ?? "code128" };
    case "tone": return { mode: slug };
    case "document": return { kind: slug };
    case "audio": return { op: slug };
    case "video": return { op: slug };
    case "recorder": return { mode: slug };
    case "socialImage": return { platform: slug };
    case "socialText": return { mode: slug };
    case "gif": return { source: GIF[slug] ?? "images" };
    case "none":
    case null:
    case undefined:
      return undefined;
    default: throw new Error(`Unknown preset mode: ${mode}`);
  }
}

// Option sets are shared by reference so the generated registry stays small.
const OPTIONS = {
  batchImages: [
    { key: "format", label: "Output format", type: "select", default: "webp", options: [{ value: "webp", label: "WebP" }, { value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }] },
  ],
  pdfProtect: [
    { key: "password", label: "Open password", type: "password", default: "" },
    { key: "ownerPassword", label: "Owner password (optional)", type: "password", default: "" },
    { key: "allowPrinting", label: "Allow printing", type: "boolean", default: true },
    { key: "allowCopying", label: "Allow copying text", type: "boolean", default: true },
    { key: "allowEditing", label: "Allow editing and forms", type: "boolean", default: true },
  ],
  pdfChangePassword: [
    { key: "currentPassword", label: "Current password (empty if none)", type: "password", default: "" },
    { key: "password", label: "New open password", type: "password", default: "" },
    { key: "ownerPassword", label: "Owner password (optional)", type: "password", default: "" },
    { key: "allowPrinting", label: "Allow printing", type: "boolean", default: true },
    { key: "allowCopying", label: "Allow copying text", type: "boolean", default: true },
    { key: "allowEditing", label: "Allow editing and forms", type: "boolean", default: true },
  ],
  pdfRestrict: [
    { key: "currentPassword", label: "Current password (empty if none)", type: "password", default: "" },
    { key: "ownerPassword", label: "Owner password (required)", type: "password", default: "" },
    { key: "allowPrinting", label: "Allow printing", type: "boolean", default: false },
    { key: "allowCopying", label: "Allow copying text", type: "boolean", default: false },
    { key: "allowEditing", label: "Allow editing and forms", type: "boolean", default: false },
  ],
  pdfToImages: [
    { key: "format", label: "Output format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }] },
    { key: "dpi", label: "Resolution (DPI)", type: "number", default: 150, min: 72, max: 600 },
  ],
  imageCompress: [
    { key: "format", label: "Output format", type: "select", default: "same", options: [{ value: "same", label: "Same as source" }, { value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }, { value: "avif", label: "AVIF" }] },
    { key: "quality", label: "Quality", type: "range", default: 80, min: 1, max: 100, step: 1 },
    { key: "maxDimension", label: "Longest side (px)", type: "number", min: 1, placeholder: "Leave empty for original size" },
  ],
  imageConvert: [
    { key: "format", label: "Output format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }, { value: "avif", label: "AVIF" }, { value: "gif", label: "GIF" }] },
    { key: "quality", label: "Quality", type: "range", default: 85, min: 1, max: 100, step: 1, showWhen: { key: "format", equals: "jpeg" } },
    { key: "background", label: "Background for transparency", type: "color", default: "#ffffff" },
  ],
  imageConvertAlpha: [
    { key: "format", label: "Output format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }, { value: "avif", label: "AVIF" }, { value: "gif", label: "GIF" }] },
    { key: "quality", label: "Quality", type: "range", default: 85, min: 1, max: 100, step: 1, showWhen: { key: "format", equals: "jpeg" } },
  ],
  imageResize: [
    { key: "width", label: "Width (px)", type: "number", min: 1 },
    { key: "height", label: "Height (px)", type: "number", min: 1 },
    { key: "lockAspect", label: "Lock aspect ratio", type: "boolean", default: true },
  ],
  imageCrop: [
    { key: "aspect", label: "Aspect ratio", type: "select", default: "free", options: [{ value: "free", label: "Free" }, { value: "1:1", label: "1:1" }, { value: "4:5", label: "4:5" }, { value: "16:9", label: "16:9" }] },
  ],
  imageRotate: [
    { key: "angle", label: "Rotation (degrees)", type: "number", default: 0, min: -180, max: 180 },
    { key: "flip", label: "Flip", type: "select", default: "none", options: [{ value: "none", label: "None" }, { value: "horizontal", label: "Horizontal" }, { value: "vertical", label: "Vertical" }] },
  ],
  imageEffects: [
    { key: "intensity", label: "Intensity", type: "range", default: 50, min: 0, max: 100, step: 1 },
    { key: "preset", label: "Look", type: "select", default: "default", options: [{ value: "default", label: "Default" }, { value: "strong", label: "Strong" }, { value: "subtle", label: "Subtle" }] },
  ],
  pdfMerge: [{ key: "outputName", label: "Output file name", type: "text", default: "merged.pdf" }],
  pdfMosaic: [{ key: "outputName", label: "Output file name", type: "text", default: "", placeholder: "Automatic from the source name" }],
  pdfSplit: [
    { key: "mode", label: "Split mode", type: "select", default: "ranges", options: [{ value: "ranges", label: "Page ranges" }, { value: "each", label: "Every page" }, { value: "every-n", label: "Every N pages" }] },
    { key: "ranges", label: "Ranges", type: "text", placeholder: "1-3, 5, 8-10", showWhen: { key: "mode", equals: "ranges" } },
    { key: "pagesPerFile", label: "Pages per file", type: "number", default: 1, min: 1 },
  ],
  csvStudio: [
    { key: "view", label: "View", type: "select", default: "table", options: [{ value: "table", label: "Table" }, { value: "columns", label: "Columns" }, { value: "chart", label: "Chart" }] },
    { key: "delimiter", label: "Delimiter", type: "select", default: ",", options: [{ value: "auto", label: "Detect" }, { value: ",", label: "Comma" }, { value: ";", label: "Semicolon" }, { value: "\t", label: "Tab" }] },
    { key: "hasHeader", label: "First row is a header", type: "boolean", default: true },
  ],
  jsonStudio: [
    { key: "view", label: "View", type: "select", default: "raw", options: [{ value: "raw", label: "Raw" }, { value: "tree", label: "Tree" }, { value: "table", label: "Table" }, { value: "schema", label: "Schema" }] },
    { key: "indent", label: "Indentation", type: "select", default: "2", options: [{ value: "2", label: "2 spaces" }, { value: "4", label: "4 spaces" }, { value: "tab", label: "Tab" }] },
    { key: "sortKeys", label: "Sort keys", type: "boolean", default: false },
  ],
  password: [
    { key: "length", label: "Length", type: "number", default: 20, min: 4, max: 256 },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
    { key: "lower", label: "Lowercase (a–z)", type: "boolean", default: true },
    { key: "upper", label: "Uppercase (A–Z)", type: "boolean", default: true },
    { key: "digits", label: "Digits (0–9)", type: "boolean", default: true },
    { key: "symbols", label: "Symbols", type: "boolean", default: false },
    { key: "avoidAmbiguous", label: "Avoid look-alike characters", type: "boolean", default: true },
  ],
  passphrase: [
    { key: "words", label: "Words", type: "number", default: 4, min: 2, max: 20 },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
    { key: "separator", label: "Separator", type: "text", default: "-" },
    { key: "capitalize", label: "Capitalize words", type: "boolean", default: false },
    { key: "addDigit", label: "Append digit", type: "boolean", default: false },
  ],
  pinGenerator: [
    { key: "length", label: "Digits", type: "number", default: 6, min: 3, max: 16 },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
  ],
  randomString: [
    { key: "length", label: "Length", type: "number", default: 32, min: 8, max: 256 },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
    { key: "charset", label: "Character set", type: "text", default: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-" },
  ],
  secretGenerator: [
    { key: "bytes", label: "Random bytes", type: "number", default: 32, min: 1, max: 128 },
    { key: "encoding", label: "Encoding", type: "select", default: "base64url", options: [{ value: "base64url", label: "Base64URL" }, { value: "hex", label: "Hex" }] },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
  ],
  randomBytes: [
    { key: "bytes", label: "Random bytes", type: "number", default: 32, min: 1, max: 128 },
    { key: "howMany", label: "How many", type: "number", default: 1, min: 1, max: 50 },
  ],
  unit: [
    { key: "dimension", label: "Dimension", type: "select", default: "length", options: [{ value: "length", label: "Length" }, { value: "weight", label: "Weight" }, { value: "speed", label: "Speed" }, { value: "area", label: "Area" }, { value: "volume", label: "Volume" }, { value: "data", label: "Data" }] },
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From unit", type: "text", default: "km" },
    { key: "to", label: "To unit", type: "text", default: "mi" },
  ],
  unitLength: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "m", options: ["mm", "cm", "m", "km", "in", "ft", "yd", "mi", "nmi", "micron", "nm", "angstrom", "fathom", "furlong", "mil"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "ft", options: ["mm", "cm", "m", "km", "in", "ft", "yd", "mi", "nmi", "micron", "nm", "angstrom", "fathom", "furlong", "mil"].map((value) => ({ value, label: value })) },
  ],
  unitWeight: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "kg", options: ["mg", "g", "kg", "t", "tonne", "ug", "ct", "oz", "lb", "st", "us_ton", "uk_ton", "grain"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "lb", options: ["mg", "g", "kg", "t", "tonne", "ug", "ct", "oz", "lb", "st", "us_ton", "uk_ton", "grain"].map((value) => ({ value, label: value })) },
  ],
  unitTemperature: [
    { key: "value", label: "Value", type: "number", default: 0 },
    { key: "from", label: "From", type: "select", default: "c", options: [{ value: "c", label: "Celsius (°C)" }, { value: "f", label: "Fahrenheit (°F)" }, { value: "k", label: "Kelvin (K)" }, { value: "r", label: "Rankine (°R)" }] },
    { key: "to", label: "To", type: "select", default: "f", options: [{ value: "c", label: "Celsius (°C)" }, { value: "f", label: "Fahrenheit (°F)" }, { value: "k", label: "Kelvin (K)" }, { value: "r", label: "Rankine (°R)" }] },
  ],
  unitSpeed: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "km/h", options: ["m/s", "km/h", "mph", "knot", "ft/s", "mach"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "mph", options: ["m/s", "km/h", "mph", "knot", "ft/s", "mach"].map((value) => ({ value, label: value })) },
  ],
  unitArea: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "m²", options: ["mm²", "cm²", "m²", "km²", "in²", "ft²", "yd²", "acre", "hectare", "mi²"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "ft²", options: ["mm²", "cm²", "m²", "km²", "in²", "ft²", "yd²", "acre", "hectare", "mi²"].map((value) => ({ value, label: value })) },
  ],
  unitVolume: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "l", options: ["ml", "l", "m³", "cm³", "mm³", "tsp", "tbsp", "floz", "cup", "pint", "quart", "gallon", "in³", "ft³"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "gallon", options: ["ml", "l", "m³", "cm³", "mm³", "tsp", "tbsp", "floz", "cup", "pint", "quart", "gallon", "in³", "ft³"].map((value) => ({ value, label: value })) },
  ],
  unitBytes: [
    { key: "value", label: "Value", type: "number", default: 1 },
    { key: "from", label: "From", type: "select", default: "MB", options: ["bit", "B", "KB", "kB", "MB", "GB", "TB", "PB", "KiB", "MiB", "GiB", "TiB"].map((value) => ({ value, label: value })) },
    { key: "to", label: "To", type: "select", default: "MiB", options: ["bit", "B", "KB", "kB", "MB", "GB", "TB", "PB", "KiB", "MiB", "GiB", "TiB"].map((value) => ({ value, label: value })) },
  ],
  zip: [
    { key: "tab", label: "Mode", type: "select", default: "create", options: [{ value: "create", label: "Create" }, { value: "extract", label: "Extract" }, { value: "browse", label: "Browse" }] },
    { key: "compression", label: "Compression", type: "select", default: "balanced", options: [{ value: "store", label: "Store" }, { value: "fast", label: "Fast" }, { value: "balanced", label: "Balanced" }, { value: "smallest", label: "Smallest" }] },
  ],
  imageConvertBg: [
    { key: "format", label: "Output format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }, { value: "avif", label: "AVIF" }, { value: "gif", label: "GIF" }] },
    { key: "quality", label: "Quality", type: "range", default: 85, min: 1, max: 100, step: 1, showWhen: { key: "format", equals: "jpeg" } },
    { key: "background", label: "Background for transparency", type: "color", default: "#ffffff", showWhen: { key: "format", equals: "jpeg" } },
  ],
  textAnalyzer: [
    { key: "focus", label: "Show", type: "select", default: "all", options: [{ value: "all", label: "All counts" }, { value: "words", label: "Words" }, { value: "reading", label: "Reading time" }] },
    { key: "wpm", label: "Words per minute", type: "number", default: 200, min: 1 },
  ],
  qr: [
    { key: "mode", label: "Content", type: "select", default: "text", options: [{ value: "text", label: "Text / URL" }, { value: "wifi", label: "Wi-Fi" }, { value: "vcard", label: "Contact" }] },
    { key: "size", label: "Image size (px)", type: "number", default: 512, min: 64, max: 2048 },
    { key: "format", label: "Format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "svg", label: "SVG" }] },
    { key: "errorCorrection", label: "Error correction", type: "select", default: "M", options: [{ value: "L", label: "L (7%)" }, { value: "M", label: "M (15%)" }, { value: "Q", label: "Q (25%)" }, { value: "H", label: "H (30%)" }] },
    { key: "ssid", label: "Network name (SSID)", type: "text", default: "", showWhen: { key: "mode", equals: "wifi" } },
    { key: "password", label: "Wi-Fi password", type: "password", default: "", showWhen: { key: "mode", equals: "wifi" } },
    { key: "encryption", label: "Security", type: "select", default: "WPA", options: [{ value: "WPA", label: "WPA/WPA2" }, { value: "WEP", label: "WEP" }, { value: "nopass", label: "None" }], showWhen: { key: "mode", equals: "wifi" } },
    { key: "hidden", label: "Hidden network", type: "boolean", default: false, showWhen: { key: "mode", equals: "wifi" } },
    { key: "name", label: "Full name", type: "text", default: "", showWhen: { key: "mode", equals: "vcard" } },
    { key: "organization", label: "Organization", type: "text", default: "", showWhen: { key: "mode", equals: "vcard" } },
    { key: "phone", label: "Phone", type: "text", default: "", showWhen: { key: "mode", equals: "vcard" } },
    { key: "email", label: "Email", type: "text", default: "", showWhen: { key: "mode", equals: "vcard" } },
    { key: "url", label: "Website", type: "text", default: "", showWhen: { key: "mode", equals: "vcard" } },
  ],
  wifiQr: [
    { key: "ssid", label: "Network name (SSID)", type: "text", default: "" },
    { key: "password", label: "Password", type: "password", default: "" },
    { key: "encryption", label: "Security", type: "select", default: "WPA", options: [{ value: "WPA", label: "WPA/WPA2" }, { value: "WEP", label: "WEP" }, { value: "nopass", label: "None" }] },
    { key: "hidden", label: "Hidden network", type: "boolean", default: false },
    { key: "size", label: "Image size (px)", type: "number", default: 512, min: 64, max: 2048 },
  ],
  vcardQr: [
    { key: "name", label: "Full name", type: "text", default: "" },
    { key: "organization", label: "Organization", type: "text", default: "" },
    { key: "title", label: "Title", type: "text", default: "" },
    { key: "phone", label: "Phone", type: "text", default: "" },
    { key: "email", label: "Email", type: "text", default: "" },
    { key: "url", label: "Website", type: "text", default: "" },
    { key: "address", label: "Address", type: "text", default: "" },
    { key: "size", label: "Image size (px)", type: "number", default: 512, min: 64, max: 2048 },
    { key: "format", label: "Format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "svg", label: "SVG" }] },
  ],
  audioEdit: [
    { key: "start", label: "Start (seconds)", type: "number", default: 0, min: 0 },
    { key: "end", label: "End (seconds)", type: "number", min: 0 },
  ],
  audioVolume: [
    { key: "start", label: "Start (seconds)", type: "number", default: 0, min: 0 },
    { key: "end", label: "End (seconds)", type: "number", min: 0 },
    { key: "fadeIn", label: "Fade in (seconds)", type: "number", default: 0, min: 0 },
    { key: "fadeOut", label: "Fade out (seconds)", type: "number", default: 0, min: 0 },
  ],
  audioFade: [
    { key: "start", label: "Start (seconds)", type: "number", default: 0, min: 0 },
    { key: "end", label: "End (seconds)", type: "number", min: 0 },
    { key: "fadeIn", label: "Fade in (seconds)", type: "number", default: 2, min: 0 },
    { key: "fadeOut", label: "Fade out (seconds)", type: "number", default: 2, min: 0 },
  ],
  videoStart: [
    { key: "start", label: "Start (seconds)", type: "number", default: 0, min: 0 },
  ],
  videoEdit: [
    { key: "quality", label: "Quality", type: "select", default: "medium", options: [{ value: "low", label: "Low" }, { value: "medium", label: "Medium" }, { value: "high", label: "High" }] },
    { key: "start", label: "Start (seconds)", type: "number", default: 0, min: 0 },
  ],
  color: [
    { key: "color", label: "Color", type: "color", default: "#3366cc" },
  ],
  paletteGen: [
    { key: "color", label: "Base color", type: "color", default: "#3366cc" },
    { key: "harmony", label: "Harmony", type: "select", default: "analogous", options: [{ value: "analogous", label: "Analogous" }, { value: "complementary", label: "Complementary" }, { value: "triadic", label: "Triadic" }, { value: "split-complementary", label: "Split complementary" }, { value: "tetradic", label: "Tetradic" }, { value: "monochromatic", label: "Monochromatic" }] },
    { key: "count", label: "Palette colors", type: "number", default: 5, min: 1, max: 12 },
    { key: "steps", label: "Shade steps", type: "number", default: 10, min: 2, max: 20 },
  ],
  contrastChecker: [
    { key: "foreground", label: "Foreground", type: "color", default: "#111827" },
    { key: "background", label: "Background", type: "color", default: "#ffffff" },
  ],
  codeGen: [
    { key: "language", label: "SQL dialect", type: "select", default: "sql", options: [{ value: "sql", label: "Standard SQL" }, { value: "postgresql", label: "PostgreSQL" }, { value: "mysql", label: "MySQL" }, { value: "sqlite", label: "SQLite" }] },
  ],
  sqlInsert: [
    { key: "dialect", label: "Dialect", type: "select", default: "postgres", options: [{ value: "postgres", label: "PostgreSQL" }, { value: "mysql", label: "MySQL" }, { value: "mssql", label: "SQL Server" }] },
    { key: "table", label: "Table name", type: "text", default: "data" },
  ],
  playground: [
    { key: "mode", label: "Output mode", type: "select", default: "preview", options: [{ value: "preview", label: "Preview" }, { value: "code", label: "Code" }] },
    { key: "markup", label: "Sample HTML (CSS playground)", type: "textarea", default: "<h1>Hello</h1><p>Style this text.</p>" },
  ],
  codeImage: [
    { key: "code", label: "Code or text", type: "textarea", default: "const greeting = 'Hello, ToolKit!';\nconsole.log(greeting);", placeholder: "Paste code or text to render" },
    { key: "title", label: "Title", type: "text", default: "", placeholder: "Optional title" },
    { key: "width", label: "Width (px)", type: "number", default: 900, min: 320, max: 4096 },
    { key: "height", label: "Height (px)", type: "number", default: 480, min: 200, max: 4096 },
    { key: "padding", label: "Padding (px)", type: "number", default: 40, min: 12, max: 200 },
    { key: "fontSize", label: "Font size (px)", type: "number", default: 18, min: 9, max: 64 },
    { key: "background", label: "Background", type: "color", default: "#111827" },
    { key: "accent", label: "Accent bar", type: "color", default: "#ff8a5b" },
  ],
  ogImage: [
    { key: "title", label: "Title", type: "text", default: "ToolKit", placeholder: "Open Graph title" },
    { key: "code", label: "Subtitle or description", type: "textarea", default: "Free, private browser tools. Your files stay on your device.", placeholder: "Card body text" },
    { key: "width", label: "Width (px)", type: "number", default: 1200, min: 320, max: 4096 },
    { key: "height", label: "Height (px)", type: "number", default: 630, min: 200, max: 4096 },
    { key: "padding", label: "Padding (px)", type: "number", default: 72, min: 12, max: 200 },
    { key: "fontSize", label: "Font size (px)", type: "number", default: 34, min: 9, max: 64 },
    { key: "background", label: "Background", type: "color", default: "#111820" },
    { key: "accent", label: "Accent bar", type: "color", default: "#ff8a5b" },
  ],
  cssBorderRadius: [
    { key: "tl", label: "Top left", type: "number", default: 16, min: 0 },
    { key: "tr", label: "Top right", type: "number", default: 16, min: 0 },
    { key: "br", label: "Bottom right", type: "number", default: 16, min: 0 },
    { key: "bl", label: "Bottom left", type: "number", default: 16, min: 0 },
    { key: "unit", label: "Unit", type: "select", default: "px", options: [{ value: "px", label: "px" }, { value: "rem", label: "rem" }, { value: "%", label: "%" }] },
  ],
  cssTypeScale: [
    { key: "base", label: "Base size (px)", type: "number", default: 16, min: 1, max: 200 },
    { key: "ratio", label: "Scale ratio", type: "number", default: 1.25, min: 1.01, max: 3, step: 0.01 },
    { key: "steps", label: "Steps", type: "number", default: 8, min: 1, max: 20 },
  ],
  cssSpacing: [
    { key: "base", label: "Base unit (px)", type: "number", default: 8, min: 1, max: 100 },
    { key: "steps", label: "Steps", type: "number", default: 8, min: 1, max: 24 },
  ],
  cssGlass: [
    { key: "blur", label: "Blur (px)", type: "range", default: 16, min: 0, max: 100, step: 1 },
    { key: "opacity", label: "Opacity", type: "number", default: 0.15, min: 0, max: 1, step: 0.01 },
    { key: "radius", label: "Border radius (px)", type: "number", default: 20, min: 0, max: 200 },
    { key: "borderColor", label: "Border color", type: "text", default: "rgba(255, 255, 255, 0.35)" },
    { key: "background", label: "Background override", type: "text", default: "", placeholder: "Optional CSS color" },
  ],
  cssNeumorphism: [
    { key: "shape", label: "Surface shape", type: "select", default: "flat", options: [{ value: "flat", label: "Flat" }, { value: "concave", label: "Concave" }, { value: "convex", label: "Convex" }, { value: "pressed", label: "Pressed" }] },
    { key: "background", label: "Background", type: "color", default: "#e8eef5" },
    { key: "size", label: "Distance (px)", type: "number", default: 14, min: 1, max: 80 },
    { key: "radius", label: "Border radius (px)", type: "number", default: 18, min: 0, max: 100 },
  ],
  cssNeoBrutal: [
    { key: "border", label: "Border width (px)", type: "number", default: 3, min: 1, max: 20 },
    { key: "offset", label: "Shadow offset (px)", type: "number", default: 6, min: 0, max: 40 },
    { key: "radius", label: "Border radius (px)", type: "number", default: 0, min: 0, max: 50 },
    { key: "background", label: "Background", type: "color", default: "#fffdf6" },
    { key: "borderColor", label: "Border color", type: "color", default: "#111111" },
    { key: "shadowColor", label: "Shadow color", type: "color", default: "#111111" },
  ],
  cssButton: [
    { key: "variant", label: "Variant", type: "select", default: "solid", options: [{ value: "solid", label: "Solid" }, { value: "outline", label: "Outline" }, { value: "soft", label: "Soft" }, { value: "neo-brutal", label: "Neo-brutal" }] },
    { key: "background", label: "Background", type: "color", default: "#155e75" },
    { key: "color", label: "Text color", type: "color", default: "#ffffff" },
    { key: "radius", label: "Border radius (px)", type: "number", default: 10, min: 0, max: 100 },
    { key: "paddingY", label: "Vertical padding (px)", type: "number", default: 12, min: 0, max: 100 },
    { key: "paddingX", label: "Horizontal padding (px)", type: "number", default: 22, min: 0, max: 100 },
    { key: "border", label: "Border width (px)", type: "number", default: 1, min: 0, max: 20 },
    { key: "borderColor", label: "Border color", type: "color", default: "#155e75" },
  ],
  cssBlob: [
    { key: "seed", label: "Seed", type: "number", default: 1, min: 1 },
    { key: "points", label: "Control points", type: "number", default: 8, min: 4, max: 16 },
  ],
  cssResponsiveFont: [
    { key: "minPx", label: "Min font size (px)", type: "number", default: 16, min: 1, max: 500 },
    { key: "maxPx", label: "Max font size (px)", type: "number", default: 36, min: 1, max: 500 },
    { key: "minVw", label: "Min viewport (px)", type: "number", default: 360, min: 100, max: 10000 },
    { key: "maxVw", label: "Max viewport (px)", type: "number", default: 1200, min: 101, max: 10000 },
  ],
  bgWallpaper: [
    { key: "style", label: "Style", type: "select", default: "wallpaper", options: [{ value: "wallpaper", label: "Wallpaper" }, { value: "linear", label: "Linear gradient" }, { value: "mesh", label: "Mesh gradient" }, { value: "pattern", label: "Pattern" }, { value: "noise", label: "Noise" }] },
    { key: "width", label: "Width (px)", type: "number", default: 1920, min: 1, max: 16384 },
    { key: "height", label: "Height (px)", type: "number", default: 1080, min: 1, max: 16384 },
    { key: "colors", label: "Colors (comma-separated)", type: "text", default: "#ff8a5b, #3b82f6, #111827" },
    { key: "angle", label: "Angle (deg)", type: "number", default: 135, min: 0, max: 360 },
    { key: "noise", label: "Add subtle grain", type: "boolean", default: true },
  ],
  bgMesh: [
    { key: "width", label: "Width (px)", type: "number", default: 1920, min: 1, max: 16384 },
    { key: "height", label: "Height (px)", type: "number", default: 1080, min: 1, max: 16384 },
    { key: "colors", label: "Colors (comma-separated)", type: "text", default: "#ff8a5b, #3b82f6, #111827" },
    { key: "layers", label: "Mesh layers", type: "number", default: 5, min: 2, max: 16 },
    { key: "seed", label: "Seed", type: "number", default: 1, min: 0, max: 9999 },
  ],
  bgPattern: [
    { key: "width", label: "Width (px)", type: "number", default: 1920, min: 1, max: 16384 },
    { key: "height", label: "Height (px)", type: "number", default: 1080, min: 1, max: 16384 },
    { key: "pattern", label: "Pattern", type: "select", default: "dots", options: [{ value: "dots", label: "Dots" }, { value: "grid", label: "Grid" }, { value: "stripes", label: "Stripes" }, { value: "checks", label: "Checks" }] },
    { key: "colors", label: "Colors (comma-separated)", type: "text", default: "#1d2430, #f6f3ec" },
    { key: "size", label: "Tile size (px)", type: "number", default: 48, min: 4, max: 500 },
  ],
  bgCssPattern: [
    { key: "pattern", label: "Pattern", type: "select", default: "dots", options: [{ value: "dots", label: "Dots" }, { value: "grid", label: "Grid" }, { value: "stripes", label: "Stripes" }, { value: "checks", label: "Checks" }, { value: "waves", label: "Waves" }] },
    { key: "size", label: "Tile size (px)", type: "number", default: 24, min: 2, max: 500 },
  ],
  bgNoise: [
    { key: "width", label: "Width (px)", type: "number", default: 1920, min: 1, max: 16384 },
    { key: "height", label: "Height (px)", type: "number", default: 1080, min: 1, max: 16384 },
    { key: "intensity", label: "Intensity", type: "range", default: 60, min: 0, max: 255, step: 1 },
    { key: "scale", label: "Grain scale (px)", type: "number", default: 1, min: 1, max: 20 },
    { key: "monochrome", label: "Monochrome", type: "boolean", default: true },
  ],
  bgCssNoise: [
    { key: "type", label: "Noise type", type: "select", default: "fractalNoise", options: [{ value: "fractalNoise", label: "Fractal noise" }, { value: "turbulence", label: "Turbulence" }] },
    { key: "frequency", label: "Base frequency", type: "number", default: 0.75, min: 0.01, max: 4, step: 0.05 },
    { key: "octaves", label: "Octaves", type: "number", default: 3, min: 1, max: 8 },
    { key: "seed", label: "Seed", type: "number", default: 1, min: 0, max: 9999 },
    { key: "opacity", label: "Opacity", type: "number", default: 0.35, min: 0, max: 1, step: 0.05 },
  ],
  bgCssGradient: [
    { key: "type", label: "Gradient type", type: "select", default: "linear", options: [{ value: "linear", label: "Linear" }, { value: "radial", label: "Radial" }] },
    { key: "angle", label: "Angle (deg)", type: "number", default: 135, min: 0, max: 360, showWhen: { key: "type", equals: "linear" } },
  ],
  fontPairing: [
    { key: "index", label: "Pairing preset", type: "select", default: "", options: [{ value: "", label: "All pairings" }, { value: "0", label: "Warm editorial (Fraunces + DM Sans)" }, { value: "1", label: "Technical (Inter + JetBrains Mono)" }, { value: "2", label: "Classic (Playfair Display + Source Sans 3)" }, { value: "3", label: "Modern product (Space Grotesk + IBM Plex Sans)" }, { value: "4", label: "Reading (Newsreader + Inter)" }] },
  ],
  favicon: [
    { key: "background", label: "Background", type: "color", default: "#151922" },
    { key: "foreground", label: "Foreground (text icons)", type: "color", default: "#ffffff" },
    { key: "radius", label: "Corner radius (0–1)", type: "range", default: 0.22, min: 0, max: 1, step: 0.02 },
  ],
  placeholderImage: [
    { key: "width", label: "Width (px)", type: "number", default: 1200, min: 1, max: 16384 },
    { key: "height", label: "Height (px)", type: "number", default: 630, min: 1, max: 16384 },
    { key: "text", label: "Label text", type: "text", default: "", placeholder: "Defaults to W × H" },
    { key: "format", label: "Format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }, { value: "svg", label: "SVG" }] },
    { key: "background", label: "Background", type: "color", default: "#e9e5dc" },
    { key: "color", label: "Text color", type: "color", default: "#2a3542" },
    { key: "quality", label: "Quality (JPEG/WebP)", type: "number", default: 0.95, min: 0.01, max: 1, step: 0.01 },
  ],
  totp: [
    { key: "secret", label: "Base32 secret", type: "text", default: "JBSWY3DPEHPK3PXP", placeholder: "Base32 secret or paste otpauth:// URI as input" },
    { key: "issuer", label: "Issuer", type: "text", default: "Example" },
    { key: "label", label: "Account label", type: "text", default: "user@example.com" },
    { key: "digits", label: "Digits", type: "select", default: "6", options: [{ value: "6", label: "6 digits" }, { value: "7", label: "7 digits" }, { value: "8", label: "8 digits" }] },
    { key: "period", label: "Period (seconds)", type: "number", default: 30, min: 1 },
    { key: "algorithm", label: "Algorithm", type: "select", default: "SHA-1", options: [{ value: "SHA-1", label: "SHA-1" }, { value: "SHA-256", label: "SHA-256" }, { value: "SHA-512", label: "SHA-512" }] },
    { key: "counter", label: "HOTP counter", type: "number", default: 0, min: 0 },
  ],
  uuidGen: [
    { key: "version", label: "UUID version", type: "select", default: "v4", options: [{ value: "v4", label: "UUID v4 (random)" }, { value: "v7", label: "UUID v7 (time-ordered)" }] },
    { key: "howMany", label: "How many", type: "number", default: 5, min: 1, max: 500 },
  ],
  nanoidGen: [
    { key: "howMany", label: "How many", type: "number", default: 5, min: 1, max: 500 },
    { key: "length", label: "Length", type: "number", default: 21, min: 1, max: 64 },
    { key: "alphabet", label: "Alphabet", type: "text", default: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-" },
  ],
  keyPairGeneric: [
    { key: "algorithm", label: "Algorithm", type: "select", default: "ed25519", options: [{ value: "ed25519", label: "Ed25519" }, { value: "rsa", label: "RSA" }, { value: "ecdsa", label: "ECDSA (P-256)" }] },
    { key: "bits", label: "RSA key size (bits)", type: "select", default: "2048", options: [{ value: "2048", label: "2048" }, { value: "3072", label: "3072" }, { value: "4096", label: "4096" }], showWhen: { key: "algorithm", equals: "rsa" } },
  ],
  keyPairSsh: [
    { key: "algorithm", label: "Algorithm", type: "select", default: "ed25519", options: [{ value: "ed25519", label: "Ed25519" }, { value: "rsa", label: "RSA" }] },
    { key: "bits", label: "RSA key size (bits)", type: "select", default: "2048", options: [{ value: "2048", label: "2048" }, { value: "3072", label: "3072" }, { value: "4096", label: "4096" }], showWhen: { key: "algorithm", equals: "rsa" } },
  ],
  keyPairRsa: [
    { key: "bits", label: "Key size (bits)", type: "select", default: "2048", options: [{ value: "2048", label: "2048" }, { value: "3072", label: "3072" }, { value: "4096", label: "4096" }] },
  ],
  refQuery: [
    { key: "query", label: "Filter", type: "text", default: "", placeholder: "Type to filter entries…" },
  ],
  semverCalc: [
    { key: "bump", label: "Bump", type: "select", default: "none", options: [{ value: "none", label: "None" }, { value: "major", label: "Major" }, { value: "minor", label: "Minor" }, { value: "patch", label: "Patch" }] },
    { key: "compare", label: "Compare against", type: "text", default: "", placeholder: "e.g. 1.2.3" },
    { key: "range", label: "Check range", type: "text", default: "", placeholder: "e.g. ^1.0.0" },
  ],
  request: [
    { key: "url", label: "Request URL", type: "text", default: "https://example.com", placeholder: "https://example.com" },
    { key: "method", label: "Method", type: "select", default: "GET", options: ["GET", "POST", "PUT", "PATCH", "DELETE"].map((value) => ({ value, label: value })) },
    { key: "headers", label: "Headers (one per line)", type: "textarea", default: "", placeholder: "Accept: application/json" },
    { key: "body", label: "Body", type: "textarea", default: "" },
    { key: "json", label: "Send as JSON", type: "boolean", default: true },
  ],
  findReplace: [
    { key: "search", label: "Find", type: "text", default: "", placeholder: "Text to find" },
    { key: "replace", label: "Replace with", type: "text", default: "" },
    { key: "regex", label: "Use regular expression", type: "boolean", default: false },
    { key: "flags", label: "Flags", type: "text", default: "g", placeholder: "gimsuy" },
  ],
  finance: [
    { key: "principal", label: "Principal", type: "number", default: 1000, min: 0 },
    { key: "rate", label: "Annual rate (%)", type: "number", default: 5, min: 0, step: 0.1 },
    { key: "years", label: "Years", type: "number", default: 10, min: 0 },
    { key: "compounds", label: "Compounds per year", type: "number", default: 12, min: 1 },
    { key: "contribution", label: "Contribution per period", type: "number", default: 0, min: 0 },
  ],
  finPercentCalc: [
    { key: "a", label: "Value", type: "number", default: 200 },
    { key: "b", label: "Percent (%)", type: "number", default: 15, step: 0.1 },
  ],
  finPercentChange: [
    { key: "before", label: "Before", type: "number", default: 100 },
    { key: "after", label: "After", type: "number", default: 125 },
  ],
  finRatio: [
    { key: "a", label: "A", type: "number", default: 4 },
    { key: "b", label: "B", type: "number", default: 6 },
    { key: "c", label: "Target C (solve X)", type: "number", default: 0 },
    { key: "d", label: "Check D", type: "number", default: 0 },
  ],
  finCagr: [
    { key: "begin", label: "Starting value", type: "number", default: 1000, min: 0.01 },
    { key: "end", label: "Ending value", type: "number", default: 2000 },
    { key: "years", label: "Years", type: "number", default: 10, min: 0.01 },
  ],
  finLoan: [
    { key: "principal", label: "Loan amount", type: "number", default: 250000, min: 0 },
    { key: "rate", label: "Annual rate (%)", type: "number", default: 6.5, min: 0, step: 0.1 },
    { key: "years", label: "Term (years)", type: "number", default: 30, min: 1 },
  ],
  finEmi: [
    { key: "principal", label: "Loan amount", type: "number", default: 100000, min: 0 },
    { key: "rate", label: "Annual rate (%)", type: "number", default: 8, min: 0, step: 0.1 },
    { key: "years", label: "Term (years)", type: "number", default: 5, min: 1 },
  ],
  finDiscount: [
    { key: "price", label: "Original price", type: "number", default: 100, min: 0 },
    { key: "percent", label: "Discount (%)", type: "number", default: 20, min: 0, max: 100, step: 0.1 },
    { key: "second", label: "Stacked discount (%)", type: "number", default: 0, min: 0, max: 100, step: 0.1 },
  ],
  finTip: [
    { key: "bill", label: "Bill amount", type: "number", default: 100, min: 0 },
    { key: "percent", label: "Tip (%)", type: "number", default: 15, min: 0, step: 0.5 },
    { key: "people", label: "People", type: "number", default: 2, min: 1 },
  ],
  finSimpleInterest: [
    { key: "principal", label: "Principal", type: "number", default: 1000, min: 0 },
    { key: "rate", label: "Annual rate (%)", type: "number", default: 5, min: 0, step: 0.1 },
    { key: "years", label: "Years", type: "number", default: 3, min: 0 },
  ],
  finSip: [
    { key: "monthly", label: "Monthly investment", type: "number", default: 500, min: 0 },
    { key: "rate", label: "Expected return (% p.a.)", type: "number", default: 12, min: 0, step: 0.1 },
    { key: "years", label: "Years", type: "number", default: 10, min: 1 },
  ],
  finInflation: [
    { key: "amount", label: "Amount", type: "number", default: 100, min: 0 },
    { key: "rate", label: "Inflation rate (%)", type: "number", default: 3, min: 0, step: 0.1 },
    { key: "years", label: "Years", type: "number", default: 10, min: 0 },
  ],
  finSavingsGoal: [
    { key: "goal", label: "Savings goal", type: "number", default: 10000, min: 0 },
    { key: "current", label: "Current savings", type: "number", default: 1000, min: 0 },
    { key: "monthly", label: "Monthly deposit", type: "number", default: 500, min: 0 },
    { key: "rate", label: "Annual rate (%)", type: "number", default: 5, min: 0, step: 0.1 },
  ],
  finRuleOf72: [
    { key: "rate", label: "Annual return (%)", type: "number", default: 8, min: 0.01, step: 0.1 },
    { key: "start", label: "Starting amount", type: "number", default: 1000, min: 0 },
  ],
  finUnitPrice: [
    { key: "items", label: "Items (Name | Price | Qty per line)", type: "textarea", default: "Pack A | 4.99 | 500\nPack B | 7.49 | 1000" },
    { key: "unit", label: "Unit label", type: "text", default: "g" },
  ],
  finVat: [
    { key: "amount", label: "Net amount", type: "number", default: 100, min: 0 },
    { key: "rate", label: "VAT / tax rate (%)", type: "number", default: 20, min: 0, step: 0.1 },
  ],
  finSplitBill: [
    { key: "bill", label: "Bill amount", type: "number", default: 120, min: 0 },
    { key: "tipPercent", label: "Tip (%)", type: "number", default: 15, min: 0, step: 0.5 },
    { key: "tax", label: "Tax amount", type: "number", default: 0, min: 0 },
    { key: "people", label: "People", type: "number", default: 3, min: 1 },
  ],
  finProportion: [
    { key: "a", label: "A", type: "number", default: 2 },
    { key: "b", label: "B", type: "number", default: 3 },
    { key: "c", label: "C", type: "number", default: 10 },
    { key: "d", label: "D (optional check)", type: "number", default: 0 },
  ],
  finFuelCost: [
    { key: "distanceKm", label: "Distance (km)", type: "number", default: 300, min: 0 },
    { key: "economy", label: "Fuel economy (L / 100km)", type: "number", default: 7, min: 0.1, step: 0.1 },
    { key: "pricePerLitre", label: "Price per litre", type: "number", default: 1.8, min: 0, step: 0.01 },
  ],
  finElectricityCost: [
    { key: "watts", label: "Power (Watts)", type: "number", default: 1000, min: 0 },
    { key: "hours", label: "Hours per day", type: "number", default: 8, min: 0, max: 24, step: 0.5 },
    { key: "ratePerKwh", label: "Rate per kWh", type: "number", default: 0.25, min: 0, step: 0.01 },
  ],
  finSalary: [
    { key: "rate", label: "Pay rate", type: "number", default: 30, min: 0 },
    { key: "period", label: "Pay period", type: "select", default: "hourly", options: [{ value: "hourly", label: "Hourly" }, { value: "daily", label: "Daily" }, { value: "monthly", label: "Monthly" }, { value: "annual", label: "Annual" }] },
    { key: "hours", label: "Hours per week", type: "number", default: 40, min: 1 },
    { key: "weeks", label: "Weeks per year", type: "number", default: 52, min: 1, max: 52 },
  ],
  finRoi: [
    { key: "cost", label: "Cost / investment", type: "number", default: 1000, min: 0.01 },
    { key: "gain", label: "Final value / return", type: "number", default: 1500 },
    { key: "years", label: "Years", type: "number", default: 1, min: 0.01 },
  ],
  finFreelance: [
    { key: "incomeGoal", label: "Annual income goal", type: "number", default: 80000, min: 0 },
    { key: "costs", label: "Annual business costs", type: "number", default: 6000, min: 0 },
    { key: "taxPercent", label: "Effective tax (%)", type: "number", default: 25, min: 0, max: 95 },
    { key: "billableHours", label: "Billable hours / year", type: "number", default: 1000, min: 1 },
    { key: "billableDays", label: "Billable days / year", type: "number", default: 125, min: 1 },
  ],
  finProfitMargin: [
    { key: "cost", label: "Cost", type: "number", default: 60, min: 0 },
    { key: "price", label: "Selling price", type: "number", default: 100, min: 0 },
  ],
  finMarkup: [
    { key: "cost", label: "Cost", type: "number", default: 100, min: 0 },
    { key: "markup", label: "Markup (%)", type: "number", default: 25, step: 0.1 },
  ],
  finBreakEven: [
    { key: "fixedCosts", label: "Fixed costs", type: "number", default: 10000, min: 0 },
    { key: "price", label: "Unit price", type: "number", default: 50, min: 0 },
    { key: "variableCost", label: "Variable cost / unit", type: "number", default: 30, min: 0 },
  ],
  finRevenue: [
    { key: "customers", label: "Starting customers", type: "number", default: 1000, min: 0 },
    { key: "arpu", label: "ARPU", type: "number", default: 25, min: 0 },
    { key: "growth", label: "Monthly growth (%)", type: "number", default: 5, step: 0.1 },
    { key: "months", label: "Months", type: "number", default: 12, min: 1, max: 120 },
  ],
  finCommission: [
    { key: "sales", label: "Sales amount", type: "number", default: 100000, min: 0 },
    { key: "rate", label: "Base rate (%)", type: "number", default: 5, min: 0, step: 0.1 },
    { key: "tierRate", label: "Bonus tier rate (%)", type: "number", default: 0, min: 0, step: 0.1 },
    { key: "threshold", label: "Bonus threshold", type: "number", default: 0, min: 0 },
  ],
  finRoas: [
    { key: "revenue", label: "Ad revenue", type: "number", default: 5000, min: 0 },
    { key: "spend", label: "Ad spend", type: "number", default: 1000, min: 0.01 },
  ],
  finConversion: [
    { key: "conversions", label: "Conversions", type: "number", default: 50, min: 0 },
    { key: "visitors", label: "Visitors", type: "number", default: 1000, min: 1 },
  ],
  finCtr: [
    { key: "clicks", label: "Clicks", type: "number", default: 250, min: 0 },
    { key: "impressions", label: "Impressions", type: "number", default: 10000, min: 1 },
  ],
  finCpm: [
    { key: "cost", label: "Campaign cost", type: "number", default: 500, min: 0 },
    { key: "impressions", label: "Impressions", type: "number", default: 100000, min: 1 },
  ],
  finCpc: [
    { key: "cost", label: "Campaign cost", type: "number", default: 500, min: 0 },
    { key: "clicks", label: "Clicks", type: "number", default: 250, min: 1 },
  ],
  statValues: [
    { key: "values", label: "Values", type: "textarea", default: "10, 20, 30, 40, 50", placeholder: "Enter numbers separated by commas or newlines" },
  ],
  docGen: [
    { key: "number", label: "Document number", type: "text", default: "DOC-001" },
    { key: "date", label: "Issue date", type: "text", default: "", placeholder: "YYYY-MM-DD (defaults to today)" },
    { key: "dueDate", label: "Due date", type: "text", default: "", placeholder: "YYYY-MM-DD (optional)" },
    { key: "from", label: "From", type: "textarea", default: "Your company\n123 Business Street\nCity, State" },
    { key: "to", label: "Bill / Ship to", type: "textarea", default: "Customer\nAddress" },
    { key: "items", label: "Line items (Description | Qty | Rate | Tax %)", type: "textarea", default: "Consulting services | 1 | 500 | 0" },
    { key: "currency", label: "Currency", type: "text", default: "USD" },
    { key: "taxRate", label: "Tax rate (%)", type: "number", default: 0, min: 0, max: 100 },
    { key: "discount", label: "Discount (%)", type: "number", default: 0, min: 0, max: 100 },
    { key: "notes", label: "Notes", type: "textarea", default: "" },
    { key: "footer", label: "Footer", type: "text", default: "Generated locally. No data was sent to a server." },
  ],
  docGenHours: [
    { key: "number", label: "Invoice number", type: "text", default: "INV-001" },
    { key: "date", label: "Issue date", type: "text", default: "", placeholder: "YYYY-MM-DD" },
    { key: "dueDate", label: "Due date", type: "text", default: "", placeholder: "YYYY-MM-DD" },
    { key: "from", label: "From", type: "textarea", default: "Your company\n123 Business Street\nCity, State" },
    { key: "to", label: "Bill to", type: "textarea", default: "Customer\nAddress" },
    { key: "description", label: "Service description", type: "text", default: "Professional services" },
    { key: "hours", label: "Hours", type: "number", default: 10, min: 0, step: 0.5 },
    { key: "rate", label: "Hourly rate", type: "number", default: 75, min: 0 },
    { key: "currency", label: "Currency", type: "text", default: "USD" },
    { key: "taxRate", label: "Tax rate (%)", type: "number", default: 0, min: 0, max: 100 },
    { key: "discount", label: "Discount (%)", type: "number", default: 0, min: 0, max: 100 },
    { key: "notes", label: "Notes", type: "textarea", default: "" },
  ],
  socialImage: [
    { key: "platform", label: "Platform size", type: "select", default: "instagram-post", options: [{ value: "instagram-post", label: "Instagram post" }, { value: "instagram-story", label: "Instagram story" }, { value: "x-post", label: "X post" }, { value: "linkedin-post", label: "LinkedIn post" }, { value: "youtube-thumbnail", label: "YouTube thumbnail" }] },
  ],
  textLines: [{ key: "separator", label: "Separator", type: "text", default: "\n" }],
  regex: [{ key: "flags", label: "Flags", type: "text", default: "g", placeholder: "gimsuy" }],
  base64: [{ key: "mode", label: "Mode", type: "select", default: "encode", options: [{ value: "encode", label: "Encode" }, { value: "decode", label: "Decode" }] }],
  urlTool: [{ key: "mode", label: "Mode", type: "select", default: "parse", options: [{ value: "parse", label: "Parse" }, { value: "encode", label: "Encode" }, { value: "decode", label: "Decode" }, { value: "clean", label: "Clean" }] }],
  cipherText: [{ key: "password", label: "tool.option.password", type: "password", default: "" }],
  jwtGenerator: [
    { key: "secret", label: "tool.option.secret", type: "password", default: "" },
    { key: "algorithm", label: "tool.option.algorithm", type: "select", default: "HS256", options: [{ value: "HS256", label: "HS256" }, { value: "HS512", label: "HS512" }] },
  ],
  queryStringBuilder: [{ key: "spaceEncoding", label: "tool.option.spaceEncoding", type: "select", default: "+", options: [{ value: "+", label: "+" }, { value: "%20", label: "%20" }] }],
  utmBuilder: [{ key: "lowercase", label: "tool.option.lowercase", type: "boolean", default: false }],
  conventionalCommit: [{ key: "type", label: "tool.option.commitType", type: "select", default: "feat", options: [{ value: "feat", label: "feat" }, { value: "fix", label: "fix" }, { value: "docs", label: "docs" }, { value: "chore", label: "chore" }, { value: "refactor", label: "refactor" }, { value: "test", label: "test" }] }],
  hash: [
    { key: "algorithm", label: "Algorithm", type: "select", default: "SHA-256", options: [{ value: "SHA-1", label: "SHA-1" }, { value: "SHA-256", label: "SHA-256" }, { value: "SHA-384", label: "SHA-384" }, { value: "SHA-512", label: "SHA-512" }] },
  ],
  codeFormat: [{ key: "indent", label: "Indent", type: "select", default: "2", options: [{ value: "2", label: "2 spaces" }, { value: "4", label: "4 spaces" }, { value: "tab", label: "Tab" }] }],
  random: [
    { key: "min", label: "Minimum", type: "number", default: 1 },
    { key: "max", label: "Maximum", type: "number", default: 100 },
    { key: "count", label: "How many", type: "number", default: 1, min: 1, max: 1000 },
    { key: "integer", label: "Integers only", type: "boolean", default: true },
    { key: "unique", label: "Unique values", type: "boolean", default: false },
    { key: "sorted", label: "Sort ascending", type: "boolean", default: false },
  ],
  randomCount: [
    { key: "count", label: "How many", type: "number", default: 5, min: 1, max: 100 },
  ],
  randomPicker: [
    { key: "count", label: "Pick count", type: "number", default: 1, min: 1, max: 100 },
    { key: "shuffleAll", label: "Include full shuffled list", type: "boolean", default: false },
  ],
  diceRoller: [
    { key: "sides", label: "Sides per die", type: "number", default: 6, min: 2, max: 100 },
    { key: "count", label: "Number of dice", type: "number", default: 1, min: 1, max: 100 },
  ],
  stopwatch: [
    { key: "elapsedMs", label: "Elapsed time (ms)", type: "number", default: 0, min: 0 },
    { key: "laps", label: "Lap times (ms, comma-separated)", type: "text", default: "", placeholder: "1000, 2500, 4200" },
  ],
  timer: [
    { key: "minutes", label: "Minutes", type: "number", default: 5, min: 0 },
    { key: "seconds", label: "Seconds", type: "number", default: 0, min: 0, max: 59 },
    { key: "alarm", label: "Enable completion alarm", type: "boolean", default: true },
  ],
  pomodoro: [
    { key: "focus", label: "Focus (minutes)", type: "number", default: 25, min: 1 },
    { key: "shortBreak", label: "Short break (minutes)", type: "number", default: 5, min: 1 },
    { key: "longBreak", label: "Long break (minutes)", type: "number", default: 15, min: 1 },
    { key: "cycles", label: "Cycles", type: "number", default: 4, min: 1, max: 20 },
  ],
  bmi: [
    { key: "heightCm", label: "Height (cm)", type: "number", default: 175, min: 1 },
    { key: "weightKg", label: "Weight (kg)", type: "number", default: 70, min: 1 },
  ],
  calorie: [
    { key: "weightKg", label: "Weight (kg)", type: "number", default: 70, min: 1 },
    { key: "heightCm", label: "Height (cm)", type: "number", default: 175, min: 1 },
    { key: "age", label: "Age (years)", type: "number", default: 30, min: 1 },
    { key: "sex", label: "Sex", type: "select", default: "male", options: [{ value: "male", label: "Male" }, { value: "female", label: "Female" }] },
    { key: "activity", label: "Activity level", type: "select", default: "1.55", options: [{ value: "1.2", label: "Sedentary" }, { value: "1.375", label: "Lightly active" }, { value: "1.55", label: "Moderately active" }, { value: "1.725", label: "Very active" }, { value: "1.9", label: "Extra active" }] },
    { key: "goal", label: "Goal", type: "select", default: "maintain", options: [{ value: "maintain", label: "Maintain" }, { value: "lose", label: "Lose weight (-500 kcal)" }, { value: "gain", label: "Gain weight (+500 kcal)" }] },
  ],
  ageCalc: [
    { key: "birthDate", label: "Birth date", type: "text", default: "1995-01-01", placeholder: "YYYY-MM-DD" },
  ],
  paceCalc: [
    { key: "distanceKm", label: "Distance (km)", type: "number", default: 42.195, min: 0.01, step: 0.001 },
    { key: "hours", label: "Hours", type: "number", default: 3, min: 0 },
    { key: "minutes", label: "Minutes", type: "number", default: 30, min: 0, max: 59 },
    { key: "seconds", label: "Seconds", type: "number", default: 0, min: 0, max: 59 },
  ],
  sciCalc: [
    { key: "operation", label: "Operation", type: "select", default: "sin", options: ["sin", "cos", "tan", "asin", "acos", "atan", "sqrt", "cbrt", "ln", "log10", "log2", "exp", "abs", "floor", "ceil", "round", "power", "reciprocal", "sinh", "cosh", "tanh"].map((value) => ({ value, label: value })) },
    { key: "x", label: "X", type: "number", default: 45, step: 0.1 },
    { key: "y", label: "Y (for power)", type: "number", default: 2, showWhen: { key: "operation", equals: "power" } },
    { key: "degrees", label: "Use degrees", type: "boolean", default: true },
  ],
  primeChecker: [
    { key: "number", label: "Integer", type: "number", default: 97, min: 0 },
  ],
  gcdLcm: [
    { key: "numbers", label: "Integers (comma-separated)", type: "text", default: "24, 36, 60" },
  ],
  factorialCalc: [
    { key: "number", label: "Integer (0–10000)", type: "number", default: 20, min: 0, max: 10000 },
  ],
  exponentCalc: [
    { key: "base", label: "Base", type: "number", default: 2 },
    { key: "exponent", label: "Exponent", type: "number", default: 8 },
    { key: "root", label: "Root degree", type: "number", default: 2 },
  ],
  logCalc: [
    { key: "value", label: "Value", type: "number", default: 100, min: 0.0001 },
    { key: "base", label: "Base", type: "number", default: 10, min: 0.0001 },
  ],
  moduloCalc: [
    { key: "dividend", label: "Dividend", type: "number", default: 17 },
    { key: "divisor", label: "Divisor", type: "number", default: 5 },
  ],
  quadraticSolver: [
    { key: "a", label: "a", type: "number", default: 1 },
    { key: "b", label: "b", type: "number", default: -3 },
    { key: "c", label: "c", type: "number", default: 2 },
  ],
  fractionCalc: [
    { key: "first", label: "First fraction", type: "text", default: "1/2" },
    { key: "second", label: "Second fraction", type: "text", default: "1/3" },
    { key: "operation", label: "Operation", type: "select", default: "add", options: [{ value: "add", label: "Add (+)" }, { value: "subtract", label: "Subtract (-)" }, { value: "multiply", label: "Multiply (×)" }, { value: "divide", label: "Divide (÷)" }] },
  ],
  romanNumerals: [
    { key: "direction", label: "Direction", type: "select", default: "to", options: [{ value: "to", label: "Number → Roman" }, { value: "from", label: "Roman → Number" }] },
    { key: "value", label: "Value", type: "text", default: "2026" },
  ],
  numberToWords: [
    { key: "value", label: "Number", type: "text", default: "1234" },
  ],
  amountInWords: [
    { key: "amount", label: "Amount", type: "number", default: 1250.5, step: 0.01 },
    { key: "currency", label: "Currency code", type: "text", default: "USD" },
  ],
  toneGen: [
    { key: "frequency", label: "Frequency (Hz)", type: "number", default: 440, min: 20, max: 20000 },
    { key: "duration", label: "Duration (seconds)", type: "number", default: 2, min: 0.05, max: 60, step: 0.1 },
    { key: "waveform", label: "Waveform", type: "select", default: "sine", options: [{ value: "sine", label: "Sine" }, { value: "square", label: "Square" }, { value: "saw", label: "Sawtooth" }, { value: "triangle", label: "Triangle" }] },
    { key: "amplitude", label: "Amplitude", type: "range", default: 0.5, min: 0, max: 1, step: 0.05 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  noiseGen: [
    { key: "kind", label: "Noise color", type: "select", default: "white", options: [{ value: "white", label: "White" }, { value: "pink", label: "Pink" }, { value: "brown", label: "Brown" }] },
    { key: "duration", label: "Duration (seconds)", type: "number", default: 10, min: 0.05, max: 120, step: 0.5 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  freqSweep: [
    { key: "start", label: "Start frequency (Hz)", type: "number", default: 100, min: 20 },
    { key: "end", label: "End frequency (Hz)", type: "number", default: 10000, min: 21 },
    { key: "duration", label: "Duration (seconds)", type: "number", default: 5, min: 0.1, max: 60, step: 0.1 },
    { key: "logarithmic", label: "Logarithmic sweep", type: "boolean", default: true },
    { key: "amplitude", label: "Amplitude", type: "range", default: 0.4, min: 0, max: 1, step: 0.05 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  binauralBeats: [
    { key: "leftFrequency", label: "Base / left frequency (Hz)", type: "number", default: 200, min: 20, max: 2000 },
    { key: "beatFrequency", label: "Beat difference (Hz)", type: "number", default: 10, min: 0.5, max: 40, step: 0.5 },
    { key: "duration", label: "Duration (seconds)", type: "number", default: 30, min: 0.1, max: 120, step: 0.5 },
    { key: "amplitude", label: "Amplitude", type: "range", default: 0.4, min: 0, max: 1, step: 0.05 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  dtmfGen: [
    { key: "digits", label: "DTMF digits (0–9, A–D, *, #)", type: "text", default: "1234567890#" },
    { key: "toneSeconds", label: "Tone duration (s)", type: "number", default: 0.2, min: 0.02, max: 2, step: 0.01 },
    { key: "gapSeconds", label: "Gap duration (s)", type: "number", default: 0.1, min: 0, max: 2, step: 0.01 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  metronome: [
    { key: "bpm", label: "Tempo (BPM)", type: "number", default: 120, min: 30, max: 260 },
    { key: "beats", label: "Total beats", type: "number", default: 16, min: 1, max: 256 },
    { key: "accentEvery", label: "Accent every N beats", type: "number", default: 4, min: 1, max: 16 },
    { key: "sampleRate", label: "Sample rate (Hz)", type: "select", default: "44100", options: [{ value: "44100", label: "44100" }, { value: "48000", label: "48000" }, { value: "22050", label: "22050" }] },
  ],
  dateTime: [
    { key: "hours", label: "Hours", type: "number", default: 1 },
    { key: "minutes", label: "Minutes", type: "number", default: 30 },
    { key: "seconds", label: "Seconds", type: "number", default: 0 },
    { key: "operation", label: "Operation", type: "select", default: "add", options: [{ value: "add", label: "Add" }, { value: "subtract", label: "Subtract" }] },
  ],
  dateDiff: [
    { key: "from", label: "From date", type: "text", default: "2026-01-01", placeholder: "YYYY-MM-DD" },
    { key: "to", label: "To date", type: "text", default: "2026-12-31", placeholder: "YYYY-MM-DD" },
  ],
  dateSingle: [
    { key: "date", label: "Date", type: "text", default: "", placeholder: "YYYY-MM-DD (leave empty for today)" },
  ],
  durationCalc: [
    { key: "durations", label: "Durations (one per line)", type: "textarea", default: "1h 30m\n45m" },
    { key: "second", label: "Extra duration", type: "text", default: "", placeholder: "Optional e.g. 15m 20s" },
  ],
  workingDays: [
    { key: "from", label: "From date", type: "text", default: "2026-01-01", placeholder: "YYYY-MM-DD" },
    { key: "to", label: "To date", type: "text", default: "2026-01-31", placeholder: "YYYY-MM-DD" },
    { key: "holidays", label: "Holidays (YYYY-MM-DD, comma-separated)", type: "text", default: "", placeholder: "2026-01-01" },
  ],
  addDays: [
    { key: "date", label: "Start date", type: "text", default: "", placeholder: "YYYY-MM-DD (leave empty for today)" },
    { key: "days", label: "Days to add (negative to subtract)", type: "number", default: 7 },
  ],
  worldClock: [
    { key: "zones", label: "Time zones (comma-separated)", type: "textarea", default: "UTC, America/New_York, America/Los_Angeles, Europe/London, Europe/Berlin, Asia/Kolkata, Asia/Tokyo, Australia/Sydney" },
  ],
  timezoneConv: [
    { key: "time", label: "Source date/time", type: "text", default: "", placeholder: "ISO string (leave empty for now)" },
    { key: "zones", label: "Target time zones", type: "textarea", default: "UTC, Asia/Kolkata, America/New_York, Europe/London" },
  ],
  // No text option: text-to-pdf always wraps lines, so no output switch exists.
  text: [],
  layout: [
    { key: "value", label: "Pixels (px)", type: "number", default: 24 },
    { key: "root", label: "Root font size (px)", type: "number", default: 16, min: 1, max: 100 },
  ],
  layoutClamp: [
    { key: "minPx", label: "Min size (px)", type: "number", default: 16, min: 1 },
    { key: "maxPx", label: "Max size (px)", type: "number", default: 36, min: 1 },
    { key: "minVw", label: "Min viewport (px)", type: "number", default: 360, min: 100 },
    { key: "maxVw", label: "Max viewport (px)", type: "number", default: 1200, min: 101 },
    { key: "root", label: "Root font size (px)", type: "number", default: 16, min: 1, max: 100 },
  ],
  layoutViewport: [
    { key: "vw", label: "Viewport width (vw)", type: "number", default: 50, min: 0 },
    { key: "viewportWidth", label: "Viewport width (px)", type: "number", default: 1440, min: 1 },
    { key: "px", label: "Pixels (px)", type: "number", default: 720, min: 0 },
    { key: "vh", label: "Viewport height (vh)", type: "number", default: 50, min: 0 },
    { key: "viewportHeight", label: "Viewport height (px)", type: "number", default: 900, min: 1 },
  ],
  layoutGrid: [
    { key: "grid", label: "Grid step (px)", type: "number", default: 8, min: 1, max: 200 },
    { key: "value", label: "Value to snap (px)", type: "number", default: 30 },
    { key: "root", label: "Root font size (px)", type: "number", default: 16, min: 1, max: 100 },
  ],
  layoutGolden: [
    { key: "value", label: "Total size", type: "number", default: 1000, min: 1 },
    { key: "base", label: "Type scale base (px)", type: "number", default: 16, min: 1 },
  ],
  layoutNumberBase: [
    { key: "value", label: "Value", type: "text", default: "255" },
    { key: "from", label: "From base (2–36)", type: "number", default: 10, min: 2, max: 36 },
    { key: "to", label: "Custom target base (2–36)", type: "number", default: 16, min: 0, max: 36 },
  ],
  layoutAspectRatio: [
    { key: "width", label: "Width", type: "number", default: 1920, min: 1 },
    { key: "height", label: "Height", type: "number", default: 1080, min: 1 },
    { key: "targetHeight", label: "Scale to target height (px)", type: "number", default: 0, min: 0 },
  ],
  layoutDpi: [
    { key: "width", label: "Width (px)", type: "number", default: 3000, min: 1 },
    { key: "height", label: "Height (px)", type: "number", default: 2000, min: 1 },
    { key: "dpi", label: "DPI", type: "number", default: 300, min: 1 },
    { key: "targetInches", label: "Target print width (in)", type: "number", default: 8, min: 0.1 },
  ],
  layoutResolution: [
    { key: "width", label: "Width (px)", type: "number", default: 3840, min: 1 },
    { key: "height", label: "Height (px)", type: "number", default: 2160, min: 1 },
    { key: "diagonal", label: "Screen diagonal (in)", type: "number", default: 27, min: 1, max: 200 },
  ],
  barcode: [
    { key: "value", label: "Barcode value", type: "text", default: "HELLO-123" },
    { key: "symbology", label: "Symbology", type: "select", default: "code128", options: [{ value: "code128", label: "Code 128" }, { value: "code39", label: "Code 39" }, { value: "ean13", label: "EAN-13" }, { value: "ean8", label: "EAN-8" }, { value: "upca", label: "UPC-A" }, { value: "itf14", label: "ITF-14" }] },
    { key: "scale", label: "Scale", type: "number", default: 3, min: 1, max: 20 },
    { key: "height", label: "Bar height (mm)", type: "number", default: 12, min: 5, max: 100 },
    { key: "includeText", label: "Show human-readable text", type: "boolean", default: true },
  ],
  barcodeEan: [
    { key: "value", label: "12 digits (EAN-13)", type: "text", default: "400638133393" },
    { key: "scale", label: "Scale", type: "number", default: 3, min: 1, max: 20 },
    { key: "height", label: "Bar height (mm)", type: "number", default: 12, min: 5, max: 100 },
    { key: "includeText", label: "Show digits", type: "boolean", default: true },
  ],
  barcodeUpc: [
    { key: "value", label: "11 digits (UPC-A)", type: "text", default: "03600029145" },
    { key: "scale", label: "Scale", type: "number", default: 3, min: 1, max: 20 },
    { key: "height", label: "Bar height (mm)", type: "number", default: 12, min: 5, max: 100 },
    { key: "includeText", label: "Show digits", type: "boolean", default: true },
  ],
  imageTransform: [
    { key: "format", label: "Output format", type: "select", default: "png", options: [{ value: "png", label: "PNG" }, { value: "jpeg", label: "JPEG" }, { value: "webp", label: "WebP" }] },
    { key: "angle", label: "Rotation (degrees)", type: "number", default: 0, min: -360, max: 360 },
    { key: "flipH", label: "Flip horizontally", type: "boolean", default: false },
    { key: "flipV", label: "Flip vertically", type: "boolean", default: false },
  ],
  audioJoiner: [
    { key: "gapSeconds", label: "Gap between files (seconds)", type: "number", default: 0, min: 0, max: 60, step: 0.1 },
    { key: "crossfadeSeconds", label: "Crossfade (seconds)", type: "number", default: 0, min: 0, max: 30, step: 0.1 },
  ],
  watermarkText: [
    { key: "text", label: "Text", type: "text", default: "", placeholder: "Text to add to the image" },
  ],
  memeText: [
    { key: "topText", label: "Top text", type: "text", default: "", placeholder: "Top line" },
    { key: "bottomText", label: "Bottom text", type: "text", default: "", placeholder: "Bottom line" },
  ],
  captionText: [
    { key: "caption", label: "Caption", type: "text", default: "", placeholder: "Caption text" },
  ],
  colorBlindType: [
    { key: "type", label: "Vision type", type: "select", default: "deuteranopia", options: [
      { value: "protanopia", label: "Protanopia" }, { value: "deuteranopia", label: "Deuteranopia" },
      { value: "tritanopia", label: "Tritanopia" }, { value: "protanomaly", label: "Protanomaly" },
      { value: "deuteranomaly", label: "Deuteranomaly" }, { value: "tritanomaly", label: "Tritanomaly" },
      { value: "achromatopsia", label: "Achromatopsia" },
    ] },
  ],
  imageRedact: [
    { key: "x", label: "Left edge (0 to 1 of width)", type: "number", default: 0.1, min: 0, max: 1, step: 0.01 },
    { key: "y", label: "Top edge (0 to 1 of height)", type: "number", default: 0.1, min: 0, max: 1, step: 0.01 },
    { key: "width", label: "Width (0 to 1 of image)", type: "number", default: 0.3, min: 0.01, max: 1, step: 0.01 },
    { key: "height", label: "Height (0 to 1 of image)", type: "number", default: 0.2, min: 0.01, max: 1, step: 0.01 },
  ],
  pdfAnnotate: [
    { key: "text", label: "Annotation text", type: "text", default: "", placeholder: "Note text" },
    { key: "x", label: "X position (points from left)", type: "number", default: 60, min: 0 },
    { key: "y", label: "Y position (points from bottom)", type: "number", default: 80, min: 0 },
  ],
  pdfSign: [
    { key: "name", label: "Signature text", type: "text", default: "", placeholder: "Your name" },
    { key: "x", label: "X position (points from left)", type: "number", default: 60, min: 0 },
    { key: "y", label: "Y position (points from bottom)", type: "number", default: 80, min: 0 },
  ],
  encryptPassword: [
    { key: "password", label: "Password", type: "password", default: "" },
  ],
  pdfMergeExtra: [],
};

// Image Effects picker: the Effect select is owned by the image-effects row only.
const EFFECT_CHOICES = [
  { value: "grayscale", label: "Grayscale" },
  { value: "sepia", label: "Sepia" },
  { value: "invert", label: "Invert" },
  { value: "duotone", label: "Duotone" },
  { value: "posterize", label: "Posterize" },
  { value: "threshold", label: "Threshold" },
  { value: "emboss", label: "Emboss" },
  { value: "edges", label: "Edges" },
  { value: "sketch", label: "Sketch" },
  { value: "halftone", label: "Halftone" },
  { value: "pixelate", label: "Pixelate" },
  { value: "colorize", label: "Colorize" },
  { value: "vignette", label: "Vignette" },
  { value: "grain", label: "Grain" },
  { value: "blur", label: "Blur" },
  { value: "sharpen", label: "Sharpen" },
  { value: "gamma", label: "Gamma" },
  { value: "hue", label: "Hue" },
  { value: "solarize", label: "Solarize" },
  { value: "colorblind", label: "Colorblind" },
  { value: "noir", label: "Noir" },
  { value: "warm", label: "Warm" },
  { value: "matte", label: "Matte" },
  { value: "cool", label: "Cool" },
  { value: "vintage", label: "Vintage" },
  { value: "faded", label: "Faded" },
];
OPTIONS.imageEffectsPicker = [
  { key: "effect", label: "Effect", type: "select", default: "grayscale", options: EFFECT_CHOICES },
  ...OPTIONS.imageEffects,
];
// Image Flipper: default Horizontal. None is not offered; flip mode mirrors horizontally anyway.
OPTIONS.imageFlip = [
  { key: "flip", label: "Flip", type: "select", default: "horizontal", options: [{ value: "horizontal", label: "Horizontal" }, { value: "vertical", label: "Vertical" }] },
];

// Per-tool option overrides. Each entry derives one named option set for one tool.
// omit: option keys removed for that tool. defaults: option defaults replaced for that tool.
const TOOL_OPTION_OVERRIDES = {
  "json-sort-keys": { defaults: { sortKeys: true } },
  "json-escape": { omit: ["sortKeys"] },
  "json-unescape": { omit: ["sortKeys"] },
  "json-validator": { omit: ["sortKeys"] },
  "json-diff": { omit: ["sortKeys"] },
  "json-to-sql": { omit: ["delimiter", "hasHeader"] },
  "tsv-to-csv": { omit: ["delimiter"] },
};

function optionSetFor(slug, baseKey) {
  const override = TOOL_OPTION_OVERRIDES[slug];
  if (!override) return baseKey;
  const base = baseKey ? OPTIONS[baseKey] : undefined;
  if (!base) throw new Error(`Override for ${slug} needs a family option set.`);
  const omit = override.omit ?? [];
  const defaults = override.defaults ?? {};
  for (const key of [...omit, ...Object.keys(defaults)]) {
    if (!base.some((o) => o.key === key)) throw new Error(`Override for ${slug} names ${key}, which ${baseKey} does not have.`);
  }
  const name = `${baseKey}__${slug.replace(/[^a-zA-Z0-9]/g, "_")}`;
  OPTIONS[name] = base
    .filter((o) => !omit.includes(o.key))
    .map((o) => (Object.hasOwn(defaults, o.key) ? { ...o, default: defaults[o.key] } : o));
  return name;
}

const SLUG_OPTIONS = {
  "image-effects": "imageEffectsPicker",
  "image-flip": "imageFlip",
  "audio-volume": "audioVolume",
  "video-frames": "videoStart",
  "video-thumbnails": "videoStart",
  "video-inspector": "videoStart",
  "text-analyzer": "textAnalyzer",
  "word-counter": "textAnalyzer",
  "character-counter": "textAnalyzer",
  "duplicate-word-finder": "textAnalyzer",
  "repeated-phrase-finder": "textAnalyzer",
  "sentence-counter": "textAnalyzer",
  "paragraph-counter": "textAnalyzer",
  "line-counter": "textAnalyzer",
  "social-character-counter": "textAnalyzer",
  "image-convert": "imageConvertBg",
  "batch-convert": "imageConvertBg",
  "audio-fade": "audioFade",
  "jpg-to-png": "imageConvertAlpha",
  "png-to-webp": "imageConvertAlpha",
  "jpg-to-webp": "imageConvertAlpha",
  "webp-to-png": "imageConvertAlpha",
  "avif-to-png": "imageConvertAlpha",
  "bmp-to-png": "imageConvertAlpha",
  "gif-to-png": "imageConvertAlpha",
  "pdf-interleave": "pdfMosaic",
  "pdf-n-up": "pdfMosaic",
  "pdf-booklet": "pdfMosaic",
  "batch-images": "batchImages",
  "pdf-protect": "pdfProtect",
  "pdf-change-password": "pdfChangePassword",
  "pdf-restrict": "pdfRestrict",
  "pdf-to-images": "pdfToImages",
  "image-transform": "imageTransform",
  "audio-joiner": "audioJoiner",
  "image-watermark": "watermarkText",
  "add-text-to-image": "watermarkText",
  "meme-generator": "memeText",
  "add-caption": "captionText",
  "color-blindness-simulator": "colorBlindType",
  "image-redact": "imageRedact",
  "pdf-annotate": "pdfAnnotate",
  "pdf-sign": "pdfSign",
  "encrypt-file": "encryptPassword",
  "decrypt-file": "encryptPassword",
  "encrypt-text": "cipherText",
  "decrypt-text": "cipherText",
  "jwt-generator": "jwtGenerator",
  "query-string-builder": "queryStringBuilder",
  "utm-builder": "utmBuilder",
  "conventional-commit": "conventionalCommit",
  // Unit converter aliases
  "length-converter": "unitLength",
  "weight-converter": "unitWeight",
  "temperature-converter": "unitTemperature",
  "speed-converter": "unitSpeed",
  "area-converter": "unitArea",
  "volume-converter": "unitVolume",
  "bytes-converter": "unitBytes",
  // Finance & business calculators
  "percentage-calculator": "finPercentCalc",
  "percentage-change": "finPercentChange",
  "ratio-calculator": "finRatio",
  "cagr-calculator": "finCagr",
  "loan-calculator": "finLoan",
  "emi-calculator": "finEmi",
  "discount-calculator": "finDiscount",
  "tip-calculator": "finTip",
  "simple-interest": "finSimpleInterest",
  "sip-calculator": "finSip",
  "inflation-calculator": "finInflation",
  "savings-goal": "finSavingsGoal",
  "rule-of-72": "finRuleOf72",
  "unit-price": "finUnitPrice",
  "vat-calculator": "finVat",
  "split-bill": "finSplitBill",
  "proportion-calculator": "finProportion",
  "mortgage-calculator": "finLoan",
  "fuel-cost-calculator": "finFuelCost",
  "electricity-cost-calculator": "finElectricityCost",
  "salary-calculator": "finSalary",
  "roi-calculator": "finRoi",
  "freelance-rate-calculator": "finFreelance",
  "profit-margin": "finProfitMargin",
  "markup-calculator": "finMarkup",
  "break-even-calculator": "finBreakEven",
  "revenue-calculator": "finRevenue",
  "commission-calculator": "finCommission",
  "roas-calculator": "finRoas",
  "conversion-rate": "finConversion",
  "ctr-calculator": "finCtr",
  "cpm-calculator": "finCpm",
  "cpc-calculator": "finCpc",
  "average-calculator": "statValues",
  "weighted-average": "statValues",
  // Date & time
  "date-difference": "dateDiff",
  "week-number": "dateSingle",
  "iso-8601-formatter": "dateSingle",
  "relative-time": "dateSingle",
  "countdown-timer": "dateSingle",
  "duration-calculator": "durationCalc",
  "working-days": "workingDays",
  "add-days": "addDays",
  "world-clock": "worldClock",
  "timezone-converter": "timezoneConv",
  // CSS generators
  "css-shadow": "pdfMergeExtra",
  "text-shadow-generator": "pdfMergeExtra",
  "border-radius": "cssBorderRadius",
  "type-scale": "cssTypeScale",
  "spacing-calculator": "cssSpacing",
  "glassmorphism-generator": "cssGlass",
  "neumorphism-generator": "cssNeumorphism",
  "neo-brutalism-generator": "cssNeoBrutal",
  "css-button-generator": "cssButton",
  "css-blob-generator": "cssBlob",
  "responsive-font-calculator": "cssResponsiveFont",
  // Code & OG image
  "code-to-image": "codeImage",
  "og-image-maker": "ogImage",
  // Layout & measurement
  "clamp-generator": "layoutClamp",
  "viewport-calculator": "layoutViewport",
  "grid-calculator": "layoutGrid",
  "golden-ratio": "layoutGolden",
  "number-base-converter": "layoutNumberBase",
  "aspect-ratio": "layoutAspectRatio",
  "dpi-calculator": "layoutDpi",
  "resolution-calculator": "layoutResolution",
  // Background generators
  "background-generator": "bgWallpaper",
  "mesh-gradient-generator": "bgMesh",
  "pattern-generator": "bgPattern",
  "css-pattern-generator": "bgCssPattern",
  "noise-texture-generator": "bgNoise",
  "css-noise-generator": "bgCssNoise",
  "gradient-generator": "bgCssGradient",
  // Design & image utilities
  "palette-generator": "paletteGen",
  "contrast-checker": "contrastChecker",
  "font-pairing": "fontPairing",
  "favicon-generator": "favicon",
  "text-favicon": "favicon",
  "image-to-ico": "favicon",
  "app-icon-generator": "favicon",
  "placeholder-image": "placeholderImage",
  // Security & IDs
  "totp-generator": "totp",
  "uuid-generator": "uuidGen",
  "nanoid-generator": "nanoidGen",
  "key-pair-generator": "keyPairGeneric",
  "ssh-key-generator": "keyPairSsh",
  "rsa-key-generator": "keyPairRsa",
  "passphrase-generator": "passphrase",
  "pin-generator": "pinGenerator",
  "random-string": "randomString",
  "secret-generator": "secretGenerator",
  "random-hex": "randomBytes",
  "random-base64": "randomBytes",
  // Developer reference & tools
  "http-status": "refQuery",
  "http-headers-reference": "refQuery",
  "git-commands": "refQuery",
  "semver-calculator": "semverCalc",
  "sql-minifier": "pdfMergeExtra",
  "sql-in-clause": "pdfMergeExtra",
  "sql-insert-generator": "sqlInsert",
  "html-playground": "playground",
  "css-playground": "playground",
  "javascript-playground": "playground",
  // Scientific & math
  "scientific-calculator": "sciCalc",
  "prime-checker": "primeChecker",
  "gcd-lcm": "gcdLcm",
  "factorial-calculator": "factorialCalc",
  "exponent-calculator": "exponentCalc",
  "logarithm-calculator": "logCalc",
  "modulo-calculator": "moduloCalc",
  "quadratic-solver": "quadraticSolver",
  "fraction-calculator": "fractionCalc",
  "roman-numerals": "romanNumerals",
  "number-to-words": "numberToWords",
  "amount-in-words": "amountInWords",
  // Health
  "bmi-calculator": "bmi",
  "calorie-calculator": "calorie",
  "age-calculator": "ageCalc",
  "pace-calculator": "paceCalc",
  // Timers
  "stopwatch": "stopwatch",
  "timer": "timer",
  "pomodoro-timer": "pomodoro",
  // Random
  "random-color": "randomCount",
  "random-name": "randomCount",
  "random-picker": "randomPicker",
  "dice-roller": "diceRoller",
  // Audio synthesis
  "tone-generator": "toneGen",
  "noise-generator": "noiseGen",
  "frequency-sweep": "freqSweep",
  "binaural-beats": "binauralBeats",
  "dtmf-generator": "dtmfGen",
  "metronome": "metronome",
  // QR & Barcodes
  "wifi-qr": "wifiQr",
  "vcard-qr": "vcardQr",
  "qr-scanner": "pdfMergeExtra",
  "barcode-generator": "barcode",
  "ean-barcode": "barcodeEan",
  "upc-barcode": "barcodeUpc",
  // Business documents
  "invoice-hours": "docGenHours",
  // Media
  "extract-audio": "audioEdit",
};

const NO_INPUT_IMAGES = new Set([
  "background-generator", "mesh-gradient-generator", "pattern-generator",
  "css-pattern-generator", "noise-texture-generator", "css-noise-generator",
  "gradient-generator", "placeholder-image",
]);
const MULTI_IMAGES = new Set([
  "batch-resize", "batch-convert", "batch-compress", "batch-images", "batch-rotate",
  "batch-crop", "image-combine", "contact-sheet", "screenshot-stitch-vertical", "image-transform",
  "screenshot-stitch-horizontal", "sprite-sheet-generator", "gif-maker",
  "gif-maker-media", "images-to-pdf", "video-to-gif",
]);
const FOLDER_INPUT = new Set(["batch-images", "folder-inspector", "file-size-analyzer", "duplicate-files"]);
const PDF_TEXT_INPUT = new Set(["text-to-pdf", "markdown-to-pdf", "html-to-pdf"]);
const PDF_MULTI = new Set(["pdf-merge", "pdf-interleave", "pdf-n-up", "pdf-booklet"]);
const DEV_NO_INPUT = new Set([
  "http-status", "http-headers-reference", "ascii-table", "browser-info",
  "keyboard-tester", "git-commands", "uuid-generator", "nanoid-generator",
  "random-string", "secret-generator", "key-pair-generator", "ssh-key-generator",
  "rsa-key-generator", "totp-generator", "code-to-image", "og-image-maker",
]);
const DESIGN_FILE = new Set(["svg-tools", "svg-optimizer", "svg-inspector", "svg-to-png", "font-inspector"]);
const FILES_FOLDER = new Set(["folder-inspector", "file-size-analyzer", "duplicate-files", "batch-images"]);
const FILES_MULTI = new Set(["zip-create", "file-compare"]);
const UTIL_TEXT = new Set([
  "qr-generator", "barcode-generator", "ean-barcode", "upc-barcode", "random-picker",
  "wifi-qr", "vcard-qr",
]);
const SOCIAL_TEXT = new Set([
  "social-character-counter", "caption-formatter", "line-break-formatter",
  "hashtag-formatter", "thread-splitter",
]);
const SECURITY_TEXT = new Set([
  "text-redactor", "encrypt-text", "decrypt-text", "jwt-decoder", "jwt-generator",
  "jwt-inspect", "totp-generator",
]);
const MEDIA_NO_INPUT = new Set([
  "tone-generator", "noise-generator", "frequency-sweep", "binaural-beats",
  "dtmf-generator", "metronome",
]);
const MEDIA_AUDIO = new Set([
  "audio-inspector", "audio-waveform", "audio-spectrogram", "audio-trimmer", "audio-volume",
  "audio-fade", "audio-speed", "audio-tempo", "audio-pitch", "reverse-audio",
  "normalize-audio", "remove-silence", "stereo-to-mono", "audio-converter", "audio-joiner",
  "extract-audio", "voice-recorder", "tone-generator", "noise-generator",
  "frequency-sweep", "binaural-beats", "dtmf-generator", "metronome",
]);
const MEDIA_VIDEO = new Set([
  "video-inspector", "video-frames", "video-thumbnails", "video-trim", "video-crop",
  "video-compress", "video-resize", "mute-video", "video-rotate", "video-speed",
  "video-converter", "video-to-gif", "screen-recorder", "webcam-recorder",
]);
const DOC_GEN = new Set([
  "invoice-generator", "receipt-generator", "quote-generator", "bill-generator",
  "expense-report", "packing-slip", "invoice-hours", "purchase-order",
  "proforma-invoice", "credit-note",
]);
const STOP_WORDS = new Set([
  "the", "and", "for", "with", "from", "into", "your", "you", "any", "all", "one",
  "out", "that", "this", "are", "was", "not", "per", "its", "how", "what", "then",
  "each", "every", "between", "without", "some", "more", "than", "use", "using",
]);

// Input overrides: generators that do not read the text input. Keyed by tool slug.
const INPUT_OVERRIDES = {
  "lorem-ipsum": "none",
  "color-blindness-simulator": "text",
  "mock-data-generator": "none",
  "mock-json": "none",
  "mock-csv": "none",
  "hex-viewer": "file",
  "pdf-compare": "files",
};

function inputFor(slug, cat) {
  if (Object.hasOwn(INPUT_OVERRIDES, slug)) return INPUT_OVERRIDES[slug];
  if (slug === "file-hash") return "file";
  if (slug === "exif-viewer" || slug === "exif-remover") return "file";
  if (slug === "qr-scanner") return "file";
  if (cat === "images") {
    if (slug === "webcam-photo") return "camera";
    if (slug === "text-favicon") return "text";
    if (slug === "pdf-to-images" || slug === "pdf-images") return "file";
    if (FOLDER_INPUT.has(slug)) return "folder";
    if (MULTI_IMAGES.has(slug)) return "files";
    if (NO_INPUT_IMAGES.has(slug)) return "none";
    return "file";
  }
  if (cat === "pdf") {
    if (PDF_TEXT_INPUT.has(slug)) return "text";
    if (PDF_MULTI.has(slug)) return "files";
    return "file";
  }
  if (cat === "data" || cat === "text") return "text";
  if (cat === "developer") return DEV_NO_INPUT.has(slug) ? "none" : "text";
  if (cat === "design") return DESIGN_FILE.has(slug) ? "file" : "none";
  if (cat === "files") {
    if (FILES_FOLDER.has(slug)) return "folder";
    if (FILES_MULTI.has(slug)) return "files";
    return "file";
  }
  if (cat === "utilities") return UTIL_TEXT.has(slug) ? "text" : "none";
  if (cat === "business") return "none";
  if (cat === "social") return SOCIAL_TEXT.has(slug) ? "text" : "file";
  if (cat === "security") return SECURITY_TEXT.has(slug) ? "text" : "none";
  if (cat === "media") {
    if (slug === "webcam-photo") return "camera";
    if (slug === "webcam-recorder") return "camera";
    if (slug === "voice-recorder") return "microphone";
    if (slug === "screen-recorder") return "screen";
    if (slug === "gif-maker-media") return "files";
    if (slug === "audio-joiner") return "files";
    if (MEDIA_NO_INPUT.has(slug)) return "none";
    return "file";
  }
  return "none";
}

function acceptsFor(slug, cat, input) {
  if (input === "folder") return ["*/*"];
  if (input === "files") {
    if (slug === "gif-maker-media") return ["image/*"];
    if (slug === "audio-joiner") return ["audio/*"];
    if (cat === "images") return ["image/*"];
    if (cat === "pdf") return ["application/pdf"];
    return ["*/*"];
  }
  if (input === "file") {
    if (slug === "exif-viewer" || slug === "exif-remover") return ["image/*"];
    if (slug === "qr-scanner") return ["image/*"];
    if (cat === "images") {
      if (slug === "pdf-to-images" || slug === "pdf-images") return ["application/pdf"];
      if (slug === "gif-frames") return ["image/gif"];
      if (slug.startsWith("svg-") || slug === "svg-tools") return ["image/svg+xml", ".svg"];
      return ["image/*"];
    }
    if (slug === "docx-to-pdf") return [".docx"];
    if (slug === "pptx-to-pdf") return [".pptx"];
    if (cat === "pdf") return ["application/pdf"];
    if (cat === "design") return ["image/svg+xml", ".svg", ".woff", ".woff2", ".ttf"];
    if (cat === "files") return slug.startsWith("zip") ? [".zip"] : ["*/*"];
    if (cat === "media") {
      if (slug === "extract-audio") return ["video/*"];
      return MEDIA_AUDIO.has(slug) ? ["audio/*"] : ["video/*"];
    }
    if (cat === "utilities") return [".png", ".jpg", ".jpeg", ".webp"];
    return ["*/*"];
  }
  if (input === "text" && cat === "pdf") {
    if (slug === "docx-to-pdf") return [".docx"];
    if (slug === "pptx-to-pdf") return [".pptx"];
    if (slug === "html-to-pdf") return [".html", ".htm"];
    return [".txt", ".md"];
  }
  return undefined;
}

function previewFor(slug, cat) {
  if (cat === "images") {
    if (["image-metadata", "image-dimensions", "exif-viewer", "image-compare"].includes(slug)) return "text";
    if (slug === "color-blindness-simulator") return "html";
    return "image";
  }
  if (cat === "pdf") {
    if (["pdf-to-images", "pdf-to-jpg", "pdf-to-png", "pdf-to-webp", "pdf-images", "pdf-screenshot"].includes(slug)) return "image";
    if (slug.startsWith("pdf-to-text") || slug === "pdf-word-counter" || slug.startsWith("pdf-page") || slug.includes("inspect") || slug.includes("fonts") || slug.includes("version") || slug.includes("metadata") || slug.includes("structure") || slug.includes("attachments") || slug.includes("color-space") || slug.includes("size-analyzer")) return "text";
    return "pdf";
  }
  if (cat === "data") {
    if (slug === "csv-chart") return "chart";
    if (slug.startsWith("json-") && !slug.startsWith("json-to-csv")) return "text";
    return "table";
  }
  if (cat === "developer") {
    if (slug.includes("playground") || slug.startsWith("css-") || slug.startsWith("html-") && !slug.startsWith("html-codec")) return "html";
    if (slug === "diff-checker") return "diff";
    if (DEV_NO_INPUT.has(slug) && !slug.startsWith("exif") && slug !== "code-to-image" && slug !== "og-image-maker") return "none";
    return "text";
  }
  if (cat === "text") {
    if (["markdown-to-html", "markdown-preview"].includes(slug)) return "html";
    if (slug.includes("diff")) return "diff";
    return "text";
  }
  if (cat === "design") {
    if (slug.startsWith("svg-") && slug !== "svg-to-png") return "code";
    if (slug === "svg-to-png") return "image";
    if (["color-tools", "contrast-checker", "palette-generator", "color-extractor", "image-palette"].includes(slug)) return "color";
    if (slug.startsWith("css-") || ["border-radius", "type-scale", "spacing-calculator", "glassmorphism-generator", "neumorphism-generator", "neo-brutalism-generator", "responsive-font-calculator"].includes(slug)) return "code";
    return "none";
  }
  if (cat === "files") {
    if (slug.startsWith("zip")) return "table";
    if (["file-inspector", "hex-viewer"].includes(slug)) return "text";
    return "none";
  }
  if (cat === "utilities") {
    if (slug.startsWith("qr-") || slug === "wifi-qr" || slug === "vcard-qr" || slug === "qr-scanner" || slug.includes("barcode")) return "image";
    return "text";
  }
  if (cat === "business") return DOC_GEN.has(slug) ? "pdf" : "text";
  if (cat === "social") return SOCIAL_TEXT.has(slug) ? "text" : "image";
  if (cat === "security") return slug.startsWith("exif") ? "image" : "text";
  if (cat === "media") {
    if (MEDIA_AUDIO.has(slug)) return "audio";
    if (MEDIA_VIDEO.has(slug)) return "video";
    return "image";
  }
  return "none";
}

// MP4 stays hidden in every browser until a Firefox gate is approved.
// Set to true only after that approval. While false, no tool may export "mp4".
const MP4_EXPORT_ENABLED = false;

// Name, description, and keywords overrides, keyed by tool slug.
// The research report keeps the old WebM / MP4 text, so the generator overrides it here.
// Example text for tools with a fixed input format. Emitted as the registry hint, shown as the input placeholder.
const TOOL_HINTS = {
  "utm-builder": "source=newsletter\nmedium=email\ncampaign=spring-sale",
  "conventional-commit": "feat: add login page",
};

const COPY_OVERRIDES = {
  "image-effects": {
    description: "26 effects: duotone, halftone, sketch, emboss, edges, posterize and more",
    keywords: ["image", "effects", "duotone", "halftone", "sketch", "emboss", "edges", "posterize"],
  },
  "color-blindness-simulator": {
    description: "See a palette of colors as people with color vision deficiencies do",
    keywords: ["color", "blindness", "simulator", "see", "palette", "colors", "people", "vision"],
  },
  "video-converter": {
    name: "Video Converter (WebM)",
    description: "Re-encode a video to WebM, whatever this browser can encode.",
    keywords: ["video", "converter", "webm", "encode", "whatever", "browser", "can"],
  },
};

// Tools with no real file to offer. An empty exports list is allowed only for these.
const NO_FILE_EXPORT_TOOLS = new Set(["pomodoro-timer", "stopwatch", "timer"]);

// Declared exports that the generator cannot derive. Keyed by tool slug.
// Every entry is the output of the export rules. Edit here, then run --generate.
const EXPORT_OVERRIDES = {
  // Encrypt writes the .enc file. Decrypt returns the plain text.
  "encrypt-file": ["enc"],
  "decrypt-file": ["txt"],
  "css-pattern-generator": ["txt"],
  "color-blindness-simulator": ["txt", "json"],
  "metronome": ["wav"],
  "noise-generator": ["wav"],
  "pomodoro-timer": [],
  "stopwatch": [],
  "timer": [],
  "tone-generator": ["wav"],
  "yaml-json": ["json"],
  "ascii-table": ["txt"],
  "audio-inspector": ["txt", "json"],
  "audio-spectrogram": ["png"],
  "audio-waveform": ["png"],
  "batch-compress": ["jpeg", "png", "webp", "zip"],
  "batch-crop": ["png", "zip"],
  "batch-convert": ["zip"],
  "batch-images": ["png", "jpeg", "webp"],
  "batch-resize": ["png", "zip"],
  "batch-rename": ["zip"],
  "batch-rotate": ["png", "zip"],
  "browser-info": ["txt"],
  "duplicate-files": ["txt", "json"],
  "file-compare": ["txt", "json"],
  "file-size-analyzer": ["txt", "json"],
  "gif-frames": ["png", "zip"],
  "gif-maker": ["gif"],
  "git-commands": ["txt"],
  "http-headers-reference": ["txt"],
  "http-status": ["txt"],
  "image-optimizer": ["webp"],
  "image-transform": ["png", "zip"],
  "image-to-ascii": ["txt", "html"],
  "image-viewer": ["html"],
  "keyboard-tester": ["json", "txt"],
  "mime-lookup": ["txt"],
  "mute-video": ["webm"],
  "pdf-compare": ["txt", "json"],
  "pdf-images": ["png", "zip"],
  "pdf-presentation": ["html"],
  "pdf-screenshot": ["png"],
  "pdf-size-analyzer": ["txt", "json"],
  "pdf-to-images": ["png", "jpeg"],
  "pdf-to-jpg": ["jpeg"],
  "pdf-to-png": ["png"],
  "pdf-to-webp": ["webp"],
  "qr-scanner": ["txt"],
  "screen-recorder": ["webm"],
  "video-compress": ["webm"],
  "video-converter": ["webm"],
  "video-crop": ["webm"],
  "video-frames": ["png", "zip"],
  "video-inspector": ["txt", "json"],
  "video-resize": ["webm"],
  "video-rotate": ["webm"],
  "video-speed": ["webm"],
  "video-thumbnails": ["png"],
  "video-to-gif": ["gif"],
  "video-trim": ["webm"],
  "webcam-recorder": ["webm"],
  "zip-browser": ["txt"],
  "invoice-generator": ["pdf"],
  "receipt-generator": ["pdf"],
  "quote-generator": ["pdf"],
  "bill-generator": ["pdf"],
  "expense-report": ["pdf"],
  "packing-slip": ["pdf"],
  "invoice-hours": ["pdf"],
  "purchase-order": ["pdf"],
  "proforma-invoice": ["pdf"],
  "credit-note": ["pdf"],
  "javascript-playground": ["txt"],
  "remove-metadata": ["png", "jpeg"],
  "pdf-page-numbers": ["pdf"],
  "barcode-generator": ["png"],
  "ean-barcode": ["png"],
  "upc-barcode": ["png"],
  "svg-inspector": ["txt"],
  "html-to-markdown": ["md"],
  "json-diff": ["txt"],
  "json-unescape": ["txt"],
  "json-to-typescript": ["txt"],
  "json-to-sql": ["txt"],
  "css-noise-generator": ["txt"],
};

function exportsFor(slug, cat) {
  if (Object.hasOwn(EXPORT_OVERRIDES, slug)) return [...EXPORT_OVERRIDES[slug]];
  if (cat === "images") {
    if (/-(?:webp|avif|gif|ico|svg)$/.test(slug) || slug === "text-favicon") {
      if (slug.endsWith("webp")) return ["webp"];
      if (slug.endsWith("avif")) return ["avif"];
      if (slug.endsWith("gif")) return ["gif"];
      if (slug.endsWith("svg")) return ["svg"];
      return ["ico", "png"];
    }
    if (slug.endsWith("-jpeg") || slug.endsWith("-jpg")) return ["jpeg"];
    if (slug === "images-to-pdf") return ["pdf"];
    if (slug === "image-to-base64") return ["txt"];
    if (slug.includes("metadata") || slug === "image-dimensions" || slug === "exif-viewer") return ["json"];
    return ["png"];
  }
  if (cat === "pdf") {
    if (["pdf-to-images", "pdf-to-jpg", "pdf-to-png", "pdf-to-webp", "pdf-images", "pdf-screenshot"].includes(slug)) return ["png", "jpeg", "webp"];
    if (slug === "pdf-to-text" || slug === "pdf-word-counter") return ["txt"];
    if (slug === "pdf-to-html") return ["html"];
    if (slug.startsWith("pdf-page") || slug.includes("inspect") || slug.includes("fonts") || slug.includes("version") || slug.includes("structure") || slug.includes("attachments") || slug.includes("color-space")) return ["json"];
    return ["pdf"];
  }
  if (cat === "data") {
    if (slug === "csv-chart") return ["png", "svg"];
    if (slug.startsWith("json-") && !slug.startsWith("json-to-csv")) return ["json"];
    if (slug.startsWith("statistics") || slug === "standard-deviation" || slug === "percentile-calculator") return ["json", "csv"];
    return ["csv", "json"];
  }
  if (cat === "developer") {
    if (slug === "http-client") return ["json"];
    if (["http-status", "http-headers-reference", "ascii-table", "mime-lookup", "git-commands", "browser-info", "keyboard-tester"].includes(slug)) return [];
    if (slug.includes("playground")) return ["html"];
    if (slug === "image-to-base64" || slug === "code-to-image" || slug === "og-image-maker") return slug === "code-to-image" || slug === "og-image-maker" ? ["png"] : ["txt"];
    if (slug === "hex-viewer" || slug === "file-hash") return ["txt", "json"];
    return ["txt"];
  }
  if (cat === "text") {
    if (slug === "markdown-to-html" || slug === "markdown-preview") return ["html"];
    if (slug.startsWith("markdown-editor")) return ["md", "html"];
    return ["txt"];
  }
  if (cat === "design") {
    if (slug === "svg-to-png") return ["png"];
    if (slug.startsWith("svg-")) return ["svg"];
    return ["txt"];
  }
  if (cat === "files") {
    if (slug.startsWith("zip")) return ["zip"];
    if (slug === "file-inspector" || slug === "file-type-detector" || slug === "folder-inspector") return ["json"];
    return ["blob"];
  }
  if (cat === "utilities") {
    if (slug.startsWith("qr-") || slug === "wifi-qr" || slug === "vcard-qr" || slug.includes("barcode")) return ["png", "svg"];
    return ["txt"];
  }
  if (cat === "business") return DOC_GEN.has(slug) ? ["pdf", "html"] : ["txt"];
  if (cat === "social") return SOCIAL_TEXT.has(slug) ? ["txt"] : ["png"];
  if (cat === "security") {
    return ["txt"];
  }
  if (cat === "media") {
    if (MEDIA_AUDIO.has(slug)) return ["wav"];
    if (MEDIA_VIDEO.has(slug)) return MP4_EXPORT_ENABLED ? ["webm", "mp4"] : ["webm"];
    if (slug.includes("gif")) return ["gif"];
    if (["audio-inspector", "video-inspector"].includes(slug)) return ["json"];
    return ["png"];
  }
  return ["txt"];
}

function keywordsFor(name, slug, description) {
  const raw = `${name} ${slug.replace(/-/g, " ")} ${description}`
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, " ")
    .split(/\s+/)
    .filter((w) => w.length > 2 && !STOP_WORDS.has(w));
  const out = [];
  for (const w of raw) if (!out.includes(w) && !out.includes(w.replace(/s$/, ""))) out.push(w);
  return out.slice(0, 8);
}

const OWNER_PREFIX = {
  images: "images-design", design: "images-design", pdf: "pdf-files-security",
  files: "pdf-files-security", security: "pdf-files-security",
  data: "text-data-dev", developer: "text-data-dev", text: "text-data-dev",
  utilities: "media-utils-business-social", business: "media-utils-business-social",
  social: "media-utils-business-social", media: "media-utils-business-social",
};
const OWNER_OVERRIDE = new Map(Object.entries({
  "pdf-to-images": "pdf-files-security", "pdf-images": "pdf-files-security",
  "password-generator": "pdf-files-security", "passphrase-generator": "pdf-files-security",
  "random-string": "pdf-files-security", "secret-generator": "pdf-files-security",
  "random-hex": "pdf-files-security", "random-base64": "pdf-files-security",
  "pin-generator": "pdf-files-security", "hash-generator": "pdf-files-security",
  "uuid-generator": "pdf-files-security", "nanoid-generator": "pdf-files-security",
  "file-hash": "pdf-files-security", "text-redactor": "pdf-files-security",
  "jwt-decoder": "pdf-files-security", "jwt-generator": "pdf-files-security",
  "jwt-inspect": "pdf-files-security", "totp-generator": "pdf-files-security",
  "key-pair-generator": "pdf-files-security", "ssh-key-generator": "pdf-files-security",
  "rsa-key-generator": "pdf-files-security", "encrypt-text": "pdf-files-security",
  "decrypt-text": "pdf-files-security", "encrypt-file": "pdf-files-security",
  "decrypt-file": "pdf-files-security", "zip-tool": "pdf-files-security",
  "zip-create": "pdf-files-security", "zip-browser": "pdf-files-security",
  "code-to-image": "images-design", "og-image-maker": "images-design",
  "gif-maker": "images-design", "gif-maker-media": "images-design",
  "color-tools": "images-design", "contrast-checker": "images-design",
  "clamp-generator": "images-design", "px-to-rem": "images-design",
  "viewport-calculator": "images-design", "grid-calculator": "images-design",
  "golden-ratio": "images-design", "number-base-converter": "images-design",
  "css-pattern-generator": "images-design", "css-noise-generator": "images-design",
  "background-generator": "images-design", "mesh-gradient-generator": "images-design",
  "pattern-generator": "images-design", "noise-texture-generator": "images-design",
  "gradient-generator": "images-design", "aspect-ratio": "images-design",
  "dpi-calculator": "images-design", "resolution-calculator": "images-design",
  "meme-generator": "images-design", "add-caption": "images-design",
  "timezone-converter": "text-data-dev",
  "social-character-counter": "text-data-dev", "average-calculator": "text-data-dev",
  "weighted-average": "text-data-dev",
}));

function ownerFor(slug, primary) {
  if (OWNER_OVERRIDE.has(slug)) return OWNER_OVERRIDE.get(slug);
  if (slug.startsWith("pdf-") || slug.startsWith("file-")) return "pdf-files-security";
  return OWNER_PREFIX[primary] ?? "media-utils-business-social";
}

async function readSourceData() {
  const catalog = JSON.parse(await readFile(CATALOG_URL, "utf8"));
  const md = await readFile(RESEARCH_URL, "utf8");
  const lines = md.split("\n");
  let cat = null;
  const entries = [];
  const re = /^(.+?) — ([a-z0-9]+(?:-[a-z0-9]+)*) — (.+)$/;
  for (const line of lines) {
    const h = line.match(/^### (.+?) \((\d+)\)/);
    if (h) { cat = h[1].toLowerCase(); continue; }
    if (line.startsWith("## ")) { cat = null; continue; }
    if (cat && cat !== "career") {
      const m = line.match(re);
      if (m) entries.push({ cat, name: m[1].trim(), slug: m[2], description: m[3].trim() });
    }
  }
  if (entries.length !== 694) throw new Error(`Expected 694 research entries, got ${entries.length}.`);
  const copy = new Map();
  for (const e of entries) if (!copy.has(e.slug)) copy.set(e.slug, e);
  const cats = new Map();
  for (const row of catalog) {
    if (!CATEGORY_IDS.includes(row.category)) throw new Error(`Unknown source category: ${row.category}`);
    const slug = row.id.slice(row.category.length + 1);
    if (!cats.has(slug)) cats.set(slug, []);
    cats.get(slug).push(row.category);
  }
  if (catalog.length !== 694 || cats.size !== 546) {
    throw new Error(`Source catalog drift: ${catalog.length} rows, ${cats.size} slugs.`);
  }
  for (const slug of cats.keys()) if (!copy.has(slug)) throw new Error(`No research copy for ${slug}.`);
  for (const slug of copy.keys()) if (!cats.has(slug)) throw new Error(`No source row for ${slug}.`);
  return { copy, cats };
}

const FEATURED_IDS = [
  "photo-editor", "image-compress", "image-convert", "pdf-merge", "pdf-split",
  "pdf-compress", "csv-studio", "json-formatter", "password-generator",
  "unit-converter", "zip-create", "word-counter",
];
const MOST_USED_IDS = [
  "photo-editor", "image-compress", "image-convert", "pdf-merge", "pdf-editor",
  "pdf-compress", "pdf-split", "pdf-unlock", "json-formatter", "regex-tester",
  "diff-checker", "qr-generator", "password-generator", "uuid-generator",
  "base64", "timestamp-converter",
];
const POPULAR_IDS = [...new Set([...FEATURED_IDS, ...MOST_USED_IDS])];

export function buildCatalogData() {
  const { copy, cats } = readSourceDataSync();
  const implBySlug = new Map();
  const familyBySlug = new Map();
  for (const family of FAMILIES) {
    for (const slug of family.slugs) {
      if (implBySlug.has(slug)) throw new Error(`Slug in two families: ${slug}`);
      implBySlug.set(slug, family.impl);
      familyBySlug.set(slug, family);
    }
  }
  const tools = [];
  const slugList = [...cats.keys()];
  for (const slug of Object.keys(TOOL_OPTION_OVERRIDES)) {
    if (!cats.has(slug)) throw new Error(`Option override names unknown slug: ${slug}`);
  }
  for (const slug of slugList) {
    const sourceCats = cats.get(slug);
    const primary = sourceCats[0];
    const alsoIn = sourceCats.slice(1);
    const copyOverride = Object.hasOwn(COPY_OVERRIDES, slug) ? COPY_OVERRIDES[slug] : {};
    const info = { ...copy.get(slug), ...copyOverride };
    const family = familyBySlug.get(slug);
    const impl = implBySlug.get(slug) ?? slug;
    const preset = family ? presetFor(family.mode, slug) : undefined;
    if (impl !== slug && (!preset || Object.keys(preset).length === 0)) {
      throw new Error(`Alias ${slug} -> ${impl} has no preset.`);
    }
    const input = inputFor(slug, primary);
    const keywords = info.keywords ?? keywordsFor(info.name, slug, info.description);
    const optKey = optionSetFor(slug, SLUG_OPTIONS[slug] ?? family?.opts);
    const tool = {
      id: slug,
      name: info.name,
      description: info.description,
      category: primary,
      ...(alsoIn.length ? { alsoIn } : {}),
      keywords,
      input,
      ...(acceptsFor(slug, primary, input) ? { accepts: acceptsFor(slug, primary, input) } : {}),
      ...(input === "files" || input === "folder" ? { multiple: true } : {}),
      impl,
      ...(preset ? { preset } : {}),
      ...(optKey && OPTIONS[optKey]?.length ? { options: optKey } : {}),
      preview: previewFor(slug, primary),
      exports: exportsFor(slug, primary),
      ...(FEATURED_IDS.includes(slug) ? { featured: true, quick: true } : {}),
      ...(POPULAR_IDS.includes(slug) ? { popular: true } : {}),
      ...(Object.hasOwn(TOOL_HINTS, slug) ? { hint: TOOL_HINTS[slug] } : {}),
    };
    tool._owner = family?.owner ?? ownerFor(slug, primary);
    tools.push(tool);
  }
  return { tools, families: FAMILIES, cats, copy };
}

// buildCatalogData is synchronous in the generator; the async reader is only
// used by validation. Keep one implementation by caching a sync read.
function readSourceDataSync() {
  if (!readSourceDataSync.cache) {
    const fs = requireFsSync();
    const catalog = JSON.parse(fs.readFileSync(fileURLToPath(CATALOG_URL), "utf8"));
    const md = fs.readFileSync(fileURLToPath(RESEARCH_URL), "utf8");
    const lines = md.split("\n");
    let cat = null;
    const entries = [];
    const re = /^(.+?) — ([a-z0-9]+(?:-[a-z0-9]+)*) — (.+)$/;
    for (const line of lines) {
      const h = line.match(/^### (.+?) \((\d+)\)/);
      if (h) { cat = h[1].toLowerCase(); continue; }
      if (line.startsWith("## ")) { cat = null; continue; }
      if (cat && cat !== "career") {
        const m = line.match(re);
        if (m) entries.push({ cat, name: m[1].trim(), slug: m[2], description: m[3].trim() });
      }
    }
    if (entries.length !== 694) throw new Error(`Expected 694 research entries, got ${entries.length}.`);
    const copy = new Map();
    for (const e of entries) if (!copy.has(e.slug)) copy.set(e.slug, e);
    const cats = new Map();
    for (const row of catalog) {
      if (!CATEGORY_IDS.includes(row.category)) throw new Error(`Unknown source category: ${row.category}`);
      const slug = row.id.slice(row.category.length + 1);
      if (!cats.has(slug)) cats.set(slug, []);
      cats.get(slug).push(row.category);
    }
    if (catalog.length !== 694 || cats.size !== 546) throw new Error("Source catalog drift.");
    for (const slug of cats.keys()) if (!copy.has(slug)) throw new Error(`No research copy for ${slug}.`);
    readSourceDataSync.cache = { copy, cats };
  }
  return readSourceDataSync.cache;
}

function requireFsSync() {
  // eslint-disable-next-line @typescript-eslint/no-var-requires
  return JSON.parse("{}") && globalThis.__catalogFs;
}

import fsSync from "node:fs";
globalThis.__catalogFs = fsSync;

function q(value) { return JSON.stringify(value); }

function emitRegistry(data) {
  const { tools } = data;
  const counts = {};
  for (const id of CATEGORY_IDS) counts[id] = 0;
  for (const row of tools) {
    counts[row.category]++;
    for (const c of row.alsoIn ?? []) counts[c]++;
  }
  const meta = CATEGORY_IDS.map((id, index) => {
    const [description, accent, tint] = META[id];
    return `  { id: ${q(id)}, label: ${q(LABELS[id])}, description: ${q(description)}, count: ${counts[id]}, index: ${index}, accent: ${q(accent)}, tint: ${q(tint)} }`;
  }).join(",\n");
  const optionLines = Object.entries(OPTIONS)
    .filter(([key]) => key !== "pdfMergeExtra")
    .map(([key, value]) => `  ${key}: ${q(value)}`)
    .join(",\n");
  const toolLines = tools.map((t) => {
    const parts = [
      `id:${q(t.id)}`, `name:${q(t.name)}`, `description:${q(t.description)}`,
      `category:${q(t.category)}`,
      ...(t.alsoIn?.length ? [`alsoIn:${q(t.alsoIn)}`] : []),
      `keywords:${q(t.keywords)}`, `input:${q(t.input)}`,
      ...(t.accepts ? [`accepts:${q(t.accepts)}`] : []),
      ...(t.multiple ? ["multiple:true"] : []),
      `impl:${q(t.impl)}`,
      ...(t.preset ? [`preset:${q(t.preset)}`] : []),
      ...(t.options ? [`options:O.${t.options}`] : []),
      `preview:${q(t.preview)}`, `exports:${q(t.exports)}`,
      ...(t.featured ? ["featured:true", "quick:true"] : []),
      ...(t.popular ? ["popular:true"] : []),
      ...(t.hint ? [`hint:${q(t.hint)}`] : []),
    ];
    return `  { ${parts.join(",")} },`;
  }).join("\n");
  const implIds = [...new Set(tools.map((t) => t.impl))].sort();
  const source = `// GENERATED by scripts/validate-catalog.mjs --generate. Do not edit by hand.
// Source data: src/sourceCatalog.json + reports/jellykit-research.md.
import type { CategoryId, CategoryMeta, ToolSpec } from "./types";

export const CATEGORY_ORDER: CategoryId[] = ${q(CATEGORY_IDS)};

export const CATEGORY_META: CategoryMeta[] = [
${meta},
];

const O: Record<string, ToolSpec["options"]> = {
${optionLines},
};

export const TOOLS: ToolSpec[] = [
${toolLines}
];

export const TOOL_BY_ID = new Map<string, ToolSpec>(TOOLS.map((tool) => [tool.id, tool]));

export function findTool(id: string): ToolSpec | undefined {
  return TOOL_BY_ID.get(id);
}

export function toolsForCategory(id: CategoryId): ToolSpec[] {
  return TOOLS.filter((tool) => tool.category === id || (tool.alsoIn ?? []).includes(id));
}

export function toolsForCategorySorted(id: CategoryId): ToolSpec[] {
  return toolsForCategory(id).slice().sort((a, b) => {
    const score = (tool: ToolSpec) => (tool.featured ? 2 : tool.popular ? 1 : 0);
    return score(b) - score(a) || a.name.localeCompare(b.name);
  });
}

export const ALL_IMPL_IDS: string[] = ${q(implIds)};

export const FEATURED_IDS: string[] = ${q(FEATURED_IDS)};

export const MOST_USED_IDS: string[] = ${q(MOST_USED_IDS)};

export const POPULAR_IDS: string[] = ${q(POPULAR_IDS)};
`;
  return { source, counts, implIds };
}

function emitImplMap(data, implIds) {
  const lines = [
    "# Implementation map (generated)",
    "",
    "Source of truth: `src/core/registry.ts`. Regenerate with `node scripts/validate-catalog.mjs --generate`.",
    "Each impl id maps to a dedicated feature module or a shared helper alias in `scripts/impl-aliases.json`.",
    "An impl may be owned by one agent only; cross-category aliases share that module.",
    "",
    `Distinct impl ids: ${implIds.length}. Tools: ${data.tools.length}.`,
    "",
    "## By owner",
    "",
  ];
  for (const owner of ["images-design", "text-data-dev", "pdf-files-security", "media-utils-business-social"]) {
    const ids = implIds.filter((id) => data.tools.find((t) => t.impl === id)?._owner === owner);
    lines.push(`### ${owner} (${ids.length} modules)`, "");
    lines.push(ids.map((id) => `\`${id}\``).join(", "), "");
  }
  lines.push("## Full impl-family mapping", "", "| Impl id | Owner | Aliases (canonical slug = impl id when alone) |", "| --- | --- | --- |");
  for (const id of implIds) {
    const members = data.tools.filter((t) => t.impl === id);
    const owner = members[0]._owner;
    const aliases = members.map((t) => t.id === id ? `**${t.id}**` : `${t.id} \`${q(t.preset ?? {})}\``).join(", ");
    lines.push(`| \`${id}\` | ${owner} | ${aliases} |`);
  }
  lines.push("", "## Do-not-create list (cross-category aliases)", "");
  const cross = data.tools.filter((t) => t.impl !== t.id);
  for (const t of cross) {
    lines.push(`- \`${t.id}\` → \`${t.impl}\` (${t._owner}); preset ${q(t.preset)}`);
  }
  lines.push("");
  return lines.join("\n");
}

// TypeScript 7 keeps type annotations but no longer exposes transpileModule.
// The generated registry uses a fixed, small set of annotations; strip them
// deterministically so Node can evaluate the same source the app compiles.
export function stripRegistryTypes(source) {
  return source
    .replace(/^import type .*;\n/gm, "")
    .replace(/: CategoryId\[\]/g, "")
    .replace(/: CategoryMeta\[\]/g, "")
    .replace(/: Record<string, ToolSpec\["options"\]>/g, "")
    .replace(/: ToolSpec\[\]/g, "")
    .replace(/new Map<string, ToolSpec>\(/g, "new Map(")
    .replace(/\(id: string\): ToolSpec \| undefined/g, "(id)")
    .replace(/\(id: CategoryId\)/g, "(id)")
    .replace(/\(tool: ToolSpec\)/g, "(tool)")
    .replace(/\(a: ToolSpec, b: ToolSpec\)/g, "(a, b)")
    .replace(/: string\[\]/g, "");
}

export async function loadRegistry() {
  const source = await readFile(REGISTRY_URL, "utf8");
  const js = stripRegistryTypes(source);
  if (/: (ToolSpec|CategoryId|CategoryMeta|string)\b/.test(js)) {
    throw new Error("Registry has an unexpected type annotation; extend stripRegistryTypes.");
  }
  const url = `data:text/javascript;base64,${Buffer.from(js).toString("base64")}`;
  return import(url);
}

function check(condition, message, errors) {
  if (!condition) errors.push(message);
}

export async function validate() {
  const errors = [];
  const warnings = [];
  const registry = await loadRegistry();
  const { TOOLS, TOOL_BY_ID, CATEGORY_META, CATEGORY_ORDER, ALL_IMPL_IDS,
    FEATURED_IDS, MOST_USED_IDS, POPULAR_IDS } = registry;

  check(Array.isArray(TOOLS) && TOOLS.length === 546, `Expected 546 tools, got ${TOOLS?.length}`, errors);
  check(TOOL_BY_ID instanceof Map && TOOL_BY_ID.size === TOOLS.length, "TOOL_BY_ID does not cover all tools", errors);
  const ids = new Set();
  for (const t of TOOLS) {
    check(!ids.has(t.id), `Duplicate tool id: ${t.id}`, errors);
    ids.add(t.id);
    check(typeof t.name === "string" && t.name.length > 1, `Bad name: ${t.id}`, errors);
    check(typeof t.description === "string" && t.description.length >= 12, `Short description: ${t.id}`, errors);
    const placeholder = /^(todo|tbd|description|placeholder|coming soon|n\/a|none|tool)$/i.test(t.description.trim())
      || /runs locally in your browser/i.test(t.description)
      || /\b(placeholder|sample|dummy) description\b/i.test(t.description)
      || /lorem ipsum/i.test(t.description);
    check(!placeholder, `Placeholder description: ${t.id} -> ${t.description}`, errors);
    check(CATEGORY_IDS.includes(t.category), `Unknown category: ${t.id} -> ${t.category}`, errors);
    for (const c of t.alsoIn ?? []) check(CATEGORY_IDS.includes(c), `Unknown alsoIn category: ${t.id} -> ${c}`, errors);
    check(Array.isArray(t.keywords) && t.keywords.length > 0, `Missing keywords: ${t.id}`, errors);
    check(["text", "file", "files", "folder", "camera", "microphone", "screen", "none"].includes(t.input), `Bad input: ${t.id}`, errors);
    check(["none", "text", "html", "image", "pdf", "table", "chart", "code", "diff", "color", "audio", "video", "mixed"].includes(t.preview), `Bad preview: ${t.id}`, errors);
    check(Array.isArray(t.exports), `Missing exports: ${t.id}`, errors);
    check((t.exports ?? []).length > 0 || NO_FILE_EXPORT_TOOLS.has(t.id), `Empty exports without an exception: ${t.id}`, errors);
    check(MP4_EXPORT_ENABLED || !(t.exports ?? []).includes("mp4"), `MP4 export while MP4_EXPORT_ENABLED is false: ${t.id}`, errors);
    for (const e of t.exports ?? []) check(typeof e === "string", `Bad export: ${t.id}`, errors);
    check(/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/.test(t.impl) && t.impl.length <= 48, `Bad impl id: ${t.id} -> ${t.impl}`, errors);
    if (t.preset !== undefined) {
      check(t.preset && typeof t.preset === "object" && !Array.isArray(t.preset), `Preset is not an object: ${t.id}`, errors);
      for (const [key, value] of Object.entries(t.preset ?? {})) {
        check(key.length > 0 && /^[a-zA-Z][a-zA-Z0-9]*$/.test(key), `Bad preset key: ${t.id} -> ${key}`, errors);
        check(value !== null && value !== undefined && ["string", "number", "boolean"].includes(typeof value)
          || Array.isArray(value) && value.every((v) => ["string", "number", "boolean"].includes(typeof v)),
        `Bad preset value: ${t.id} -> ${key}`, errors);
      }
      check(Object.keys(t.preset ?? {}).length > 0, `Empty preset: ${t.id}`, errors);
    }
    if (t.impl !== t.id) check(!!t.preset && Object.keys(t.preset).length > 0, `Alias without preset: ${t.id} -> ${t.impl}`, errors);
    for (const o of t.options ?? []) {
      check(typeof o.key === "string" && typeof o.label === "string" && typeof o.type === "string", `Bad option: ${t.id}`, errors);
    }
    check(findToolSafe(registry, t.id) === t, `findTool mismatch: ${t.id}`, errors);
  }

  const researchCopy = new Map();
  const md = await readFile(RESEARCH_URL, "utf8");
  let cat = null;
  for (const line of md.split("\n")) {
    const h = line.match(/^### (.+?) \((\d+)\)/);
    if (h) { cat = h[1].toLowerCase(); continue; }
    if (line.startsWith("## ")) { cat = null; continue; }
    if (cat && cat !== "career") {
      const m = line.match(/^(.+?) — ([a-z0-9]+(?:-[a-z0-9]+)*) — (.+)$/);
      if (m) {
        if (!researchCopy.has(m[2])) researchCopy.set(m[2], { name: m[1].trim(), description: m[3].trim() });
      }
    }
  }
  for (const t of TOOLS) {
    const expected = researchCopy.get(t.id);
    check(!!expected, `Tool not in research report: ${t.id}`, errors);
    if (expected) {
      const override = Object.hasOwn(COPY_OVERRIDES, t.id) ? COPY_OVERRIDES[t.id] : {};
      const wantName = override.name ?? expected.name;
      const wantDescription = override.description ?? expected.description;
      check(t.name === wantName, `Name copy mismatch: ${t.id} -> ${t.name} != ${wantName}`, errors);
      check(t.description === wantDescription, `Description copy mismatch: ${t.id}`, errors);
    }
  }

  const source = JSON.parse(await readFile(CATALOG_URL, "utf8"));
  const sourceCats = new Map();
  for (const row of source) {
    const slug = row.id.slice(row.category.length + 1);
    if (!sourceCats.has(slug)) sourceCats.set(slug, []);
    sourceCats.get(slug).push(row.category);
  }
  for (const [slug, cats] of sourceCats) {
    const t = registry.findTool(slug);
    check(!!t, `Missing tool for source slug: ${slug}`, errors);
    if (t) {
      check(t.category === cats[0], `Primary category mismatch: ${slug}`, errors);
      check(JSON.stringify(t.alsoIn ?? []) === JSON.stringify(cats.slice(1)), `alsoIn mismatch: ${slug}`, errors);
    }
  }

  check(CATEGORY_ORDER.length === 13 && CATEGORY_ORDER.every((c, i) => c === CATEGORY_IDS[i]), "CATEGORY_ORDER mismatch", errors);
  check(CATEGORY_META.length === 13, `Expected 13 categories, got ${CATEGORY_META.length}`, errors);
  for (const meta of CATEGORY_META) {
    const count = TOOLS.filter((t) => t.category === meta.id || (t.alsoIn ?? []).includes(meta.id)).length;
    check(meta.count === count, `Category count mismatch: ${meta.id} meta ${meta.count} vs ${count}`, errors);
    check(meta.count === RESEARCH_COUNTS[meta.id], `Research count mismatch: ${meta.id} ${meta.count} != ${RESEARCH_COUNTS[meta.id]}`, errors);
    check(typeof meta.index === "number" && typeof meta.accent === "string" && typeof meta.tint === "string", `Bad category meta: ${meta.id}`, errors);
  }
  check(FEATURED_IDS.length === 12 && FEATURED_IDS.every((id) => registry.findTool(id)), "Bad FEATURED_IDS", errors);
  check(MOST_USED_IDS.length === 16 && MOST_USED_IDS.every((id) => registry.findTool(id)), "Bad MOST_USED_IDS", errors);
  check(new Set(POPULAR_IDS).size === POPULAR_IDS.length && POPULAR_IDS.every((id) => registry.findTool(id)), "Bad POPULAR_IDS", errors);
  const implIds = [...new Set(TOOLS.map((t) => t.impl))].sort();
  check(ALL_IMPL_IDS.length === implIds.length && implIds.every((id, i) => ALL_IMPL_IDS[i] === id), "ALL_IMPL_IDS mismatch", errors);
  check(implIds.length <= 180, `Too many impl ids: ${implIds.length} (target <= 180)`, errors);

  let featureFiles = [];
  try {
    const walk = async (dir) => {
      const out = [];
      for (const entry of await readdir(new URL(dir, new URL("../src/features/", import.meta.url)), { withFileTypes: true })) {
        if (entry.isDirectory()) out.push(...await walk(`${dir}${entry.name}/`));
        else if (entry.name.endsWith(".ts")) out.push(entry.name.replace(/\.ts$/, ""));
      }
      return out;
    };
    featureFiles = await walk("");
  } catch {
    warnings.push("src/features/ not present yet; module-name check skipped.");
  }
  if (featureFiles.length) {
    const present = new Set([...featureFiles, ...(await readImplementationAliases()).keys()]);
    for (const id of implIds) if (!present.has(id)) warnings.push(`Missing feature module for impl: ${id}`);
  }

  // Icon completeness gate: every tool needs public/icons/<id>.webp, unless
  // its id is listed in scripts/icon-fallbacks.json (lucide tile fallback).
  const ICONS_DIR_URL = new URL("../public/icons/", import.meta.url);
  let iconFiles = new Set();
  try {
    iconFiles = new Set(await readdir(ICONS_DIR_URL));
  } catch {
    iconFiles = new Set();
  }
  let iconFallbacks = new Set();
  try {
    const parsed = JSON.parse(await readFile(new URL("./icon-fallbacks.json", import.meta.url), "utf8"));
    if (!Array.isArray(parsed)) {
      check(false, "scripts/icon-fallbacks.json is unreadable or not a JSON array: expected a JSON array of tool id strings", errors);
    } else if (parsed.some((id) => typeof id !== "string")) {
      check(false, "scripts/icon-fallbacks.json is unreadable or not a JSON array: every entry must be a tool id string", errors);
      iconFallbacks = new Set(parsed.filter((id) => typeof id === "string"));
    } else {
      iconFallbacks = new Set(parsed);
    }
  } catch (err) {
    check(false, `scripts/icon-fallbacks.json is unreadable or not a JSON array: ${err?.message ?? err}`, errors);
    iconFallbacks = new Set();
  }
  for (const id of iconFallbacks) check(ids.has(id), `Unknown tool id in scripts/icon-fallbacks.json: ${id}`, errors);
  const missingIcons = TOOLS.map((t) => t.id).filter((id) => !iconFiles.has(`${id}.webp`) && !iconFallbacks.has(id));
  check(
    missingIcons.length === 0,
    `Missing generated icons: ${missingIcons.length} of ${TOOLS.length} tools lack public/icons/<id>.webp and are not in scripts/icon-fallbacks.json (first missing: ${missingIcons.slice(0, 10).join(", ")})`,
    errors,
  );

  // A fallback id must not also have an icon file: the UI never requests it.
  for (const id of iconFallbacks) {
    check(!iconFiles.has(`${id}.webp`), `Fallback tool has an icon file; remove it from scripts/icon-fallbacks.json or delete the file: ${id}`, errors);
  }

  // Orphan files: every file in public/icons/ must be <registry-id>.webp.
  for (const file of [...iconFiles].sort()) {
    if (!file.endsWith(".webp")) {
      check(false, `Unexpected non-WebP file in public/icons/: ${file}`, errors);
    } else {
      check(ids.has(file.slice(0, -".webp".length)), `Orphan icon file in public/icons/ (id is not a registry tool): ${file}`, errors);
    }
  }

  // Every present icon must be non-empty WebP (RIFF....WEBP magic).
  for (const t of TOOLS) {
    const file = `${t.id}.webp`;
    if (!iconFiles.has(file)) continue;
    const url = new URL(file, ICONS_DIR_URL);
    let size = 0;
    try {
      size = (await stat(url)).size;
    } catch {
      size = 0;
    }
    check(size > 0, `Icon file is empty or unreadable: public/icons/${file}`, errors);
    if (size > 0) {
      const bytes = await readFile(url);
      const isWebp = bytes.length >= 12
        && bytes.toString("ascii", 0, 4) === "RIFF"
        && bytes.toString("ascii", 8, 12) === "WEBP";
      check(isWebp, `Icon file is not WebP (bad RIFF/WEBP magic): public/icons/${file}`, errors);
    }
  }

  // Manifest sync: scripts/icon-manifest.json ids, names, and categories must
  // equal the registry values (subjects are not checked here).
  {
    const mismatches = [];
    let manifest = null;
    try {
      manifest = JSON.parse(await readFile(new URL("./icon-manifest.json", import.meta.url), "utf8"));
    } catch (err) {
      check(false, `scripts/icon-manifest.json is unreadable or not valid JSON: ${err?.message ?? err}`, errors);
    }
    if (manifest !== null && !Array.isArray(manifest)) {
      check(false, "scripts/icon-manifest.json is not a JSON array", errors);
      manifest = null;
    }
    if (Array.isArray(manifest)) {
      const byId = new Map(TOOLS.map((t) => [t.id, t]));
      const seen = new Set();
      for (const entry of manifest) {
        const mid = entry?.id;
        if (typeof mid !== "string") {
          mismatches.push(`non-string manifest id: ${JSON.stringify(mid)}`);
          continue;
        }
        if (seen.has(mid)) mismatches.push(`duplicate manifest id: ${mid}`);
        seen.add(mid);
        const tool = byId.get(mid);
        if (!tool) {
          mismatches.push(`manifest id not in registry: ${mid}`);
          continue;
        }
        if (entry.name !== tool.name) mismatches.push(`${mid}: manifest name ${JSON.stringify(entry.name)} != registry ${JSON.stringify(tool.name)}`);
        if (entry.category !== tool.category) mismatches.push(`${mid}: manifest category ${JSON.stringify(entry.category)} != registry ${JSON.stringify(tool.category)}`);
      }
      for (const t of TOOLS) {
        if (!seen.has(t.id)) mismatches.push(`registry id missing from manifest: ${t.id}`);
      }
      check(
        mismatches.length === 0,
        `scripts/icon-manifest.json out of sync with registry (${mismatches.length} mismatch(es)): ${mismatches.slice(0, 10).join("; ")}${mismatches.length > 10 ? "; ..." : ""}`,
        errors,
      );
    }
  }

  const counts = {};
  for (const meta of CATEGORY_META) counts[meta.id] = meta.count;
  return {
    errors, warnings, counts, implIds,
    aliases: TOOLS.filter((t) => t.impl !== t.id).length,
    tools: TOOLS.length,
  };
}

function findToolSafe(registry, id) {
  return registry.TOOL_BY_ID.get(id);
}

async function generate() {
  const data = buildCatalogData();
  const { source, counts, implIds } = emitRegistry(data);
  await writeFile(REGISTRY_URL, source, "utf8");
  await writeFile(IMPL_MAP_URL, emitImplMap(data, implIds), "utf8");
  console.log(`Generated ${data.tools.length} tools, ${implIds.length} impl ids, ${data.tools.filter((t) => t.impl !== t.id).length} aliases.`);
  console.log("Category counts:", JSON.stringify(counts));
}

async function main() {
  if (process.argv.includes("--generate")) {
    await generate();
    return;
  }
  const result = await validate();
  for (const warning of result.warnings) console.warn(`WARN ${warning}`);
  for (const error of result.errors) console.error(`FAIL ${error}`);
  console.log(`Catalog: ${result.tools} tools, ${result.implIds.length} impl ids, ${result.aliases} aliases.`);
  console.log("Category counts:", JSON.stringify(result.counts));
  if (result.errors.length) {
    console.error(`Validation failed with ${result.errors.length} error(s).`);
    process.exitCode = 1;
  } else {
    console.log(`Validation passed (${result.warnings.length} warning(s)).`);
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  await main();
}
