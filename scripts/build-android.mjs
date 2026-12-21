// Build the Android runtime directly from the web engines. No hosted site or dist/ required.
import { build } from "vite";
import { cp, mkdir, rename, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
import { t } from "../src/core/i18n.ts";
import { TOOLS, CATEGORY_META } from "../src/core/registry.ts";

const root = fileURLToPath(new URL("../", import.meta.url));
const output = resolve(root, "native/android/app/build/generated/toolkit/assets");
const runtime = resolve(output, "runtime");
const entry = "native/android/runtime/index.html";
await mkdir(output, { recursive: true });
await build({
  root, base: "/", publicDir: false,
  // WebView versions shipped on Android may lack newer PDF.js built-ins.
  resolve: { alias: [
    { find: /^pdfjs-dist$/, replacement: "pdfjs-dist/legacy/build/pdf.mjs" },
    { find: "pdfjs-dist/build/pdf.worker.min.mjs?url", replacement: "pdfjs-dist/legacy/build/pdf.worker.min.mjs?url" },
  ] },
  build: { outDir: runtime, emptyOutDir: true, target: "chrome107", reportCompressedSize: false,
    rollupOptions: { input: resolve(root, entry) } },
});
await rename(resolve(runtime, entry), resolve(runtime, "index.html"));
for (const dir of ["art", "icons"]) await cp(resolve(root, "public", dir), resolve(runtime, dir), { recursive: true });
await writeFile(resolve(output, "catalog.json"), JSON.stringify({ categories: CATEGORY_META, tools: TOOLS, labels: Object.fromEntries(TOOLS.flatMap(tool => (tool.options ?? []).filter(option => option.label.startsWith("tool.option.")).map(option => [option.label, t(option.label)]))) }));
console.log(`Android bundle includes ${TOOLS.length} tools`);
