// No-network check for tool runs.
//
// Sampling rule (fixtures/network-sample.json, built from src/core/registry.ts):
// 1. Every surface-backed tool (impl in SURFACE_LOADERS): 176 tools.
// 2. Every generic tool whose input is file, files, or folder: 188 tools.
// 3. One generic tool per category, chosen by id order, for each category that has generic tools.
//    career has no tools in the registry, so it cannot be sampled. Reported as a gap.
// 4. color-blindness-simulator. Its input is a text palette, so rule 2 does not select it. It is kept
//    so that the palette tool is covered too.
// http-client is excluded: privacy.spec.ts verifies Run generates code without making a request.
//
// Rule per run: every request is recorded. Requests to the app origin, blob:, data:, and about: are allowed.
// Analytics hosts (cloudflareinsights) are allowed during page load only. Any other origin fails the test.
// Surface tools use their own controls. The spec only clicks [data-qa="tool-run"] when it exists.
import { expect, test, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { ANALYTICS_HOSTS, QA, loadFixture, sampleFor, type ToolInput } from "./export-helpers";

const sample = JSON.parse(readFileSync(fileURLToPath(new URL("./fixtures/network-sample.json", import.meta.url)), "utf8")) as {
  tools: Array<{ id: string; surface: boolean; input: string; reasons: string[] }>;
};

interface Seen { url: string; phase: "load" | "run"; kind: "request" | "websocket" }

function isAppOrigin(url: string, appUrl: URL): boolean {
  if (/^(blob|data|about|chrome|chrome-extension):/i.test(url)) return true; // browser-internal pages, not network
  try {
    const target = new URL(url);
    if (target.protocol.startsWith("ws")) return target.host === appUrl.host;
    return target.origin === appUrl.origin;
  } catch {
    return false;
  }
}

function isAnalytics(url: string): boolean {
  const host = new URL(url).hostname;
  return ANALYTICS_HOSTS.some((name) => host === name || host.endsWith(`.${name}`));
}

async function driveRun(page: Page, tool: { id: string; input: string; surface: boolean }) {
  const generic = !tool.surface;
  if (!generic) {
    // Surface tools: click a run control only if one carries the shared hook.
    const run = page.locator(QA.run).first();
    if (await run.count()) await run.click({ trial: false }).catch(() => undefined);
    return;
  }
  const toolInput: ToolInput = { id: tool.id, input: tool.input, accepts: null, multiple: false };
  const s = sampleFor(toolInput);
  if (s.files) {
    const tab = page.locator(QA.tabFiles);
    if (await tab.count()) await tab.first().click().catch(() => undefined);
    const chooser = page.locator(QA.fileInput).first();
    if (await chooser.count()) await chooser.setInputFiles(s.files.map(loadFixture)).catch(() => undefined);
  } else if (s.text !== undefined) {
    const area = page.locator(QA.input).first();
    if (await area.count()) await area.fill(s.text).catch(() => undefined);
  }
  const run = page.locator(QA.run).first();
  if (await run.count()) await run.click().catch(() => undefined);
}

test.describe("no network during tool runs", () => {
  for (const tool of sample.tools) {
    test(`no request leaves the app during a run: ${tool.id}`, async ({ page, baseURL }) => {
      const appUrl = new URL(baseURL ?? "http://127.0.0.1:4173");
      let phase: "load" | "run" = "load";
      const seen: Seen[] = [];
      page.on("request", (request) => seen.push({ url: request.url(), phase, kind: "request" }));
      page.on("websocket", (ws) => seen.push({ url: ws.url(), phase, kind: "websocket" }));

      await page.goto(`/tools/${tool.id}/`, { waitUntil: "domcontentloaded" });
      await expect(page.locator("h1").first()).toBeVisible({ timeout: 15000 });
      await page.waitForTimeout(1200);

      phase = "run";
      await driveRun(page, tool);
      await page.waitForTimeout(1500);

      const offenders = seen.filter((entry) => {
        if (isAppOrigin(entry.url, appUrl)) return false;
        if (entry.phase === "load" && isAnalytics(entry.url)) return false;
        return true;
      });
      const detail = offenders.map((entry) => `${entry.phase}:${entry.kind} ${entry.url}`).join(" | ");
      expect(offenders, `external requests: ${detail}`).toEqual([]);
    });
  }
});
