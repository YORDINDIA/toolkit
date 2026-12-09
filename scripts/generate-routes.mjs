// Prerender one small static HTML shell per route and locale after `vite build`.
// Run: node scripts/generate-routes.mjs
// Input: dist/index.html. Output: dist/**/index.html, sitemap.xml, robots.txt.

import { readFile, writeFile, mkdir, readdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { loadRegistry } from "./validate-catalog.mjs";

import { guideMarkup } from "../src/core/tool-guides.mjs";

const DIST = new URL("../dist/", import.meta.url);
const ENTRY = new URL("index.html", DIST);
const SITE_URL = (process.env.SITE_URL || "https://toolkit.love").replace(/\/+$/, "");
const BASE_PATH = (process.env.BASE_PATH || process.env.VITE_BASE || "").replace(/\/+$/, "");
const publicUrl = (path) => `${BASE_PATH}${path === "/" ? "/" : path.startsWith("/") ? path : `/${path}`}`;
// Root for built assets and public files: "/" locally, "/<base>/" on a sub-path deploy.
const ASSET_ROOT = publicUrl("/");
// SITE_URL may be the origin or the full Pages URL. Avoid doubling the base.
const SITE_ROOT = BASE_PATH && SITE_URL.endsWith(BASE_PATH) ? SITE_URL.slice(0, -BASE_PATH.length) : SITE_URL;

// Keep in sync with src/core/routes.ts (TS is not importable from plain Node).
const LOCALES = ["en", "zh", "ja", "es", "fr", "de", "hi", "ar"];
const LOCALE_NAME = {
  en: "English", zh: "中文", ja: "日本語", es: "Español", fr: "Français",
  de: "Deutsch", hi: "हिन्दी", ar: "العربية",
};
const PAGES = {
  recent: ["Recent files", "Files you opened in this browser, with local metadata only."],
  favorites: ["Favorites", "Your starred tools and quick actions in this browser."],
  settings: ["Settings", "Theme, recent files, and data controls."],
  privacy: ["Privacy", "No uploads, no account, and no cloud processing."],
  contact: ["Contact", "Ways to reach the ToolKit project."],
  shortcuts: ["Keyboard shortcuts", "Search, open, paste, and editor shortcuts."],
};
const TOOL_FALLBACK = "Use this free browser tool. Nothing is uploaded.";
// dist/404.html serves unknown paths on GitHub Pages. It is not indexed.
const NOT_FOUND_META = {
  title: "Page not found — ToolKit",
  description: "This address does not match a page in ToolKit. Check the spelling, or start again from home.",
  type: "website",
};

function esc(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/"/g, "&quot;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function localePath(locale, routePath) {
  const base = locale === "en" ? "" : `/${locale}`;
  return `${base}${routePath === "/" ? "/" : routePath.replace(/\/$/, "") + "/"}`.replace(/\/$/, "") || "/";
}

function fileUrl(routePath) {
  if (routePath === "/") return "index.html";
  return `${routePath.replace(/^\/+|\/+$/g, "")}/index.html`;
}

function metaFor(route, registry) {
  const { TOOLS, CATEGORY_META, findTool } = registry;
  const label = (id) => CATEGORY_META.find((c) => c.id === id)?.label ?? "Tools";
  if (route.kind === "home") {
    return {
      title: `ToolKit — ${TOOLS.length} tools that run in your browser`,
      description: `Free local-first toolbox for files, images, PDFs, data, code, text, and media. ${TOOLS.length} tools, zero uploads, no account.`,
      type: "website",
    };
  }
  if (route.kind === "category") {
    const meta = CATEGORY_META.find((c) => c.id === route.id);
    return {
      title: `${meta.label} tools (${meta.count}) — ToolKit`,
      description: `${meta.description} ${meta.count} ${meta.label.toLowerCase()} tools run locally in your browser, with no upload.`,
      type: "website",
    };
  }
  if (route.kind === "tool") {
    const tool = findTool(route.id);
    if (!tool) throw new Error(`Unknown tool route: ${route.id}`);
    const category = label(tool.category);
    return {
      title: `${tool.name} — ${category} tool | ToolKit`,
      description: `${tool.description}. Use ${tool.name} free in your browser. No upload, no account, no sign-up.`,
      type: "website",
    };
  }
  const [title, description] = PAGES[route.id];
  return { title: `${title} — ToolKit`, description, type: "website" };
}

function rewriteHtml(template, routePath, locale, meta, { indexable = true } = {}) {
  // The generator also writes dist/index.html. Strip generated metadata when
  // that file is reused as the template, rather than appending a second set.
  let html = template.replace(/(<div id="tool-guide">)[\s\S]*?<\/div>/, "$1</div>").replace(/^[ \t]*<(?:link rel="canonical"|link rel="alternate" hreflang=|meta property="og:)[^\n]*>\r?\n/gm, "");

  // Point built asset and public paths at the site root so they resolve at every depth.
  // This runs before metadata is injected so absolute canonical URLs are untouched.
  const baseSegment = BASE_PATH.replace(/^\/+|\/+$/g, "");
  const escapeRegex = (value) => value.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&");
  const assetPattern = new RegExp(`\\b(src|href)="(?:\\.\\/|\\/)?(?:${escapeRegex(baseSegment)}\\/)?((?:assets|art)\\/|sw\\.js)`, "g");
  html = html.replace(assetPattern, `$1="${ASSET_ROOT}$2`);

  const dir = locale === "ar" ? "rtl" : "ltr";
  html = /<html[^>]*>/.test(html)
    ? html.replace(/<html[^>]*>/, `<html lang="${locale}" dir="${dir}">`)
    : `<html lang="${locale}" dir="${dir}">${html}`;

  const title = meta.title + (locale === "en" ? "" : ` — ${LOCALE_NAME[locale]}`);
  html = /<title>[\s\S]*?<\/title>/.test(html)
    ? html.replace(/<title>[\s\S]*?<\/title>/, `<title>${esc(title)}</title>`)
    : html.replace("</head>", `<title>${esc(title)}</title></head>`);

  const description = esc(meta.description);
  const descTag = `<meta name="description" content="${description}" />`;
  html = /<meta\s+name="description"[^>]*\/?>/.test(html)
    ? html.replace(/<meta\s+name="description"[^>]*\/?>/, descTag)
    : html.replace("<head>", `<head>\n    ${descTag}`);

  if (!indexable) return html.replace("</head>", "  <meta name=\"robots\" content=\"noindex\" />\n  </head>");

  const canonical = `${SITE_ROOT}${publicUrl(localePath(locale, routePath))}`;
  const alternates = LOCALES.map((loc) => `<link rel="alternate" hreflang="${loc}" href="${SITE_ROOT}${publicUrl(localePath(loc, routePath))}" />`);
  alternates.push(`<link rel="alternate" hreflang="x-default" href="${SITE_ROOT}${publicUrl(localePath("en", routePath))}" />`);
  const og = [
    `<meta property="og:type" content="${meta.type}" />`,
    `<meta property="og:site_name" content="ToolKit" />`,
    `<meta property="og:title" content="${esc(title)}" />`,
    `<meta property="og:description" content="${description}" />`,
    `<meta property="og:url" content="${esc(canonical)}" />`,
    `<meta property="og:locale" content="${locale === "en" ? "en_US" : locale}" />`,
    `<meta property="og:image" content="${SITE_ROOT}${publicUrl("/art/og.webp")}" />`,
  ];
  const head = [
    `<link rel="canonical" href="${esc(canonical)}" />`,
    ...alternates,
    ...og,
  ].join("\n    ");
  html = html.replace("</head>", `    ${head}\n  </head>`);
  return html;
}

async function injectServiceWorkerPrecache(routePaths = []) {
  const swFile = new URL("sw.js", DIST);
  let source;
  try {
    source = await readFile(swFile, "utf8");
  } catch {
    throw new Error("dist/sw.js is missing. Run `vite build` before `generate:routes`.");
  }
  const assets = (await readdir(new URL("assets/", DIST))).map((name) => `/assets/${name}`);
  const artDir = new URL("art/", DIST);
  const art = (await readdir(artDir)).filter((name) => !name.endsWith(".md")).map((name) => `/art/${name}`);
  // Generated tool icons (/icons/) are runtime-cached by public/sw.js, never precached.
  const precache = [...new Set([
    "./", "./index.html",
    ...assets.sort().map(publicUrl), ...art.sort().map(publicUrl),
    ...routePaths.map((path) => (path === "/" ? "./" : publicUrl(path.replace(/\/*$/, "/")))),
  ])].filter((path) => !path.includes("/icons/"));
  const worker = source.replace(/^(?:self\.__PRECACHE__ = \[[^\n]*\];\r?\n)+/, "");
  await writeFile(swFile, `self.__PRECACHE__ = ${JSON.stringify(precache)};\n${worker}`, "utf8");
  console.log(`Service worker precache: ${precache.length} same-origin entries.`);
}

async function main() {
  let template;
  try {
    template = await readFile(ENTRY, "utf8");
  } catch {
    throw new Error("dist/index.html is missing. Run `vite build` before `generate:routes`.");
  }
  const registry = await loadRegistry();
  const routes = [{ kind: "home" }];
  for (const category of registry.CATEGORY_ORDER) routes.push({ kind: "category", id: category });
  for (const tool of registry.TOOLS) routes.push({ kind: "tool", id: tool.id });
  for (const page of Object.keys(PAGES)) routes.push({ kind: "page", id: page });

  const dryRun = process.argv.includes("--dry-run");
  const sitemap = [];
  const routePaths = [];
  let written = 0;
  let sample = null;
  for (const locale of LOCALES) {
    for (const route of routes) {
      const routePath = route.kind === "home" ? "/"
        : route.kind === "category" ? `/${route.id}/`
          : route.kind === "tool" ? `/tools/${route.id}/`
            : `/${route.id}/`;
      const fullPath = localePath(locale, routePath);
      const html = rewriteHtml(template, routePath, locale, metaFor(route, registry)).replace('<div id="tool-guide"></div>', () => '<div id="tool-guide">' + guideMarkup(locale, route.kind, route.id, BASE_PATH) + '</div>');
      if (!dryRun) {
        const target = new URL(fileUrl(fullPath), DIST);
        await mkdir(new URL("./", target), { recursive: true });
        await writeFile(target, html, "utf8");
      }
      if (locale === "zh" && route.id === "word-counter") sample = html;
      sitemap.push(fullPath);
      routePaths.push(fullPath);
      written++;
    }
  }

  const notFound = rewriteHtml(template, "/", "en", NOT_FOUND_META, { indexable: false });
  if (!dryRun) await writeFile(new URL("404.html", DIST), notFound, "utf8");

  if (!dryRun) await injectServiceWorkerPrecache(routePaths);
  const urls = sitemap.map((path) => `  <url><loc>${esc(SITE_ROOT + publicUrl(path))}</loc></url>`).join("\n");
  if (!dryRun) {
    await writeFile(new URL("sitemap.xml", DIST), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`, "utf8");
    await writeFile(new URL("robots.txt", DIST), `User-agent: *\nAllow: /\n\nSitemap: ${SITE_ROOT}${publicUrl("/sitemap.xml")}\n`, "utf8");
  }
  if (!sample) throw new Error("Missing localized word-counter route");
  if ((sample.match(/rel="canonical"/g) ?? []).length !== 1 ||
      (sample.match(/rel="alternate" hreflang=/g) ?? []).length !== LOCALES.length + 1) {
    throw new Error("Generated HTML must have a single set of locale links");
  }
  // Check the generated head rather than the pristine source template, on every build.
  for (const expected of [
    '<html lang="zh" dir="ltr">', "<title>Word Counter",
    `rel="canonical" href="${SITE_ROOT}${publicUrl("/zh/tools/word-counter")}"`,
    ...LOCALES.map((lang) => `hreflang="${lang}" href="${SITE_ROOT}${publicUrl(localePath(lang, "/tools/word-counter"))}"`),
    `hreflang="x-default" href="${SITE_ROOT}${publicUrl("/tools/word-counter")}"`,
    'name="description"',
  ]) {
    if (!sample.includes(expected)) throw new Error(`Generated HTML missing: ${expected}`);
  }
  console.log(`${dryRun ? "Dry-run" : "Generated"} ${written} static pages, sitemap.xml (${sitemap.length} URLs), robots.txt.`);
  console.log(`Site URL: ${SITE_URL}. Locales: ${LOCALES.join(", ")}.`);
}

await main();
