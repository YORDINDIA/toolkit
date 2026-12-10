import { readdir } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";

async function waitForActivation(page: Page) {
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
  await expect.poll(
    () => page.evaluate(() => Boolean(navigator.serviceWorker?.controller)),
    { timeout: 120000, intervals: [500, 1000] },
  ).toBe(true);
}

async function waitForPrecache(page: Page) {
  await waitForActivation(page);
  // Reload with an active controller before the tests that exercise warm navigation.
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect.poll(() => page.evaluate(() => Boolean(navigator.serviceWorker?.controller))).toBe(true);
}

test("service worker precaches the built manifest", async ({ page }) => {
  test.setTimeout(180000);
  // Inspect the install before an online reload can repopulate missing assets.
  await waitForActivation(page);
  const scriptUrl = await page.evaluate(() => navigator.serviceWorker.controller!.scriptURL);
  const scriptResponse = await page.request.get(scriptUrl);
  expect(scriptResponse.ok(), "active service worker script should be served").toBe(true);
  const script = await scriptResponse.text();
  const manifest = /^self\.__PRECACHE__ = (\[.*\]);$/.exec(script.split("\n", 1)[0].trimEnd())?.[1];
  expect(manifest, "generated runtime precache manifest").toBeDefined();
  const expected = new Set((JSON.parse(manifest!) as string[]).map((path) => new URL(path, scriptUrl).href));

  // Independently check the built asset inventory so omissions in manifest
  // generation cannot make the browser-cache comparison vacuously pass.
  const builtAssets = await readdir(new URL("../../dist/assets/", import.meta.url));
  expect(builtAssets).toEqual(expect.arrayContaining([
    expect.stringMatching(/^index-.+\.js$/),
    expect.stringMatching(/^index-.+\.css$/),
    expect.stringMatching(/^entry-.+\.js$/),
  ]));
  const required = [
    "./", "./index.html", "./art/favicon.svg", "./art/home-hero.webp",
    "./images/", "./tools/json-studio/", "./ar/tools/json-studio/",
    ...builtAssets.map((name) => `./assets/${name}`),
  ];
  expect(required.filter((path) => !expected.has(new URL(path, scriptUrl).href)), "required paths missing from manifest").toEqual([]);
  expect([...expected].filter((url) => new URL(url).pathname.includes("/icons/")), "tool icons are runtime-cached separately").toEqual([]);

  const keys = await page.evaluate(async () => (await caches.keys()).filter((name) => name.startsWith("toolkit-v")));
  expect(keys, "the active precache, not the separate icon cache").toHaveLength(1);
  const cached = await page.evaluate(async (key) => {
    const cache = await caches.open(key);
    const requests = await cache.keys();
    const invalidAssets: string[] = [];
    for (const request of requests) {
      const path = new URL(request.url).pathname;
      if (!path.includes("/assets/")) continue;
      const expectedTypes = /\.m?js$/.test(path) ? ["text/javascript", "application/javascript"]
        : path.endsWith(".css") ? ["text/css"]
        : path.endsWith(".wasm") ? ["application/wasm"] : null;
      if (!expectedTypes) continue;
      const response = await cache.match(request);
      const type = response?.headers.get("content-type")?.split(";")[0] ?? "";
      if (!response?.ok || !expectedTypes.includes(type)) invalidAssets.push(`${path}: ${type || "missing response"}`);
    }
    return { urls: requests.map((request) => request.url), invalidAssets };
  }, keys[0]);
  const actual = new Set(cached.urls);
  expect([...expected].filter((url) => !actual.has(url)), "manifest paths missing from Cache Storage after install").toEqual([]);
  // A development host can answer a missing script with a 200 HTML fallback.
  expect(cached.invalidAssets, "cached executable and stylesheet assets must have the expected content types").toEqual([]);
});

test("offline reload renders home and a cached tool route", async ({ page, context }) => {
  test.setTimeout(180000);
  await waitForPrecache(page);
  await context.setOffline(true);

  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator('[data-qa="app-shell"]')).toBeVisible({ timeout: 15000 });
  await expect(page.locator("h1").first()).toBeVisible();
  await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();

  let navigationError = "";
  try {
    await page.goto("/tools/json-studio/", { waitUntil: "domcontentloaded", timeout: 15000 });
    await expect(page.locator('[data-qa="app-shell"]')).toBeVisible({ timeout: 10000 });
    await expect(page.locator("h1").first()).toBeVisible({ timeout: 10000 });
    await expect(page.locator("button:visible").filter({ hasText: /Run|Preview|Generate|Redact/i }).first()).toBeVisible({ timeout: 10000 });
  } catch (error) {
    navigationError = error instanceof Error ? error.message : String(error);
  }
  expect(navigationError, `offline tool route: ${navigationError}`).toBe("");
  await context.setOffline(false);
});

test("offline tool reload works when that tool route was the last online navigation", async ({ page, context }) => {
  test.setTimeout(180000);
  await waitForPrecache(page);
  await page.goto("/tools/json-studio/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1")).toBeVisible();
  await page.waitForTimeout(300);
  await context.setOffline(true);
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator('[data-qa="app-shell"]')).toBeVisible({ timeout: 15000 });
  await expect(page.locator("h1").first()).toBeVisible();
  await context.setOffline(false);
});

test("offline reload serves tool icons from the runtime icon cache", async ({ page, context }) => {
  test.setTimeout(180000);
  await waitForPrecache(page);
  await page.goto("/images/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
  const icons = page.locator('img[src*="/icons/"]');
  await icons.first().scrollIntoViewIfNeeded();
  await expect.poll(
    () => page.evaluate(async () => {
      const keys = await caches.keys();
      const key = keys.find((name) => name.startsWith("toolkit-icons-"));
      if (!key) return 0;
      const entries = await (await caches.open(key)).keys();
      return entries.filter((request) => new URL(request.url).pathname.includes("/icons/")).length;
    }),
    { timeout: 60000, intervals: [500, 1000] },
  ).toBeGreaterThan(0);

  await context.setOffline(true);
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator('[data-qa="app-shell"]')).toBeVisible({ timeout: 15000 });
  await expect.poll(async () => icons.count(), { timeout: 15000 }).toBeGreaterThan(0);
  await icons.first().scrollIntoViewIfNeeded();
  await expect.poll(
    () => icons.first().evaluate((img) => img instanceof HTMLImageElement && img.complete && img.naturalWidth > 0),
    { timeout: 15000 },
  ).toBe(true);
  await context.setOffline(false);
});
