import { expect, test } from "@playwright/test";

async function waitForPrecache(page: import("@playwright/test").Page) {
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
  await expect.poll(
    () => page.evaluate(async () => {
      if (!("serviceWorker" in navigator)) return -1;
      await navigator.serviceWorker.ready;
      const keys = await caches.keys();
      const key = keys.find((name) => name.startsWith("toolkit-v"));
      if (!key) return -1;
      return (await (await caches.open(key)).keys()).length;
    }),
    { timeout: 120000, intervals: [500, 1000] },
  ).toBeGreaterThan(500);
  // A second online load makes sure the service worker controls the document.
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect.poll(
    () => page.evaluate(() => Boolean(navigator.serviceWorker?.controller)),
    { timeout: 15000 },
  ).toBe(true);
}

test("service worker precaches the built manifest", async ({ page }) => {
  test.setTimeout(180000);
  await waitForPrecache(page);
  const detail = await page.evaluate(async () => {
    const keys = await caches.keys();
    const key = keys.find((name) => name.startsWith("toolkit-v")) ?? "";
    const entries = (await (await caches.open(key)).keys()).map((request) => new URL(request.url).pathname);
    return { key, total: entries.length, assets: entries.filter((path) => path.startsWith("/assets/")).length, art: entries.filter((path) => path.startsWith("/art/")).length };
  });
  expect(detail.key).toMatch(/^toolkit-v/);
  expect(detail.total, JSON.stringify(detail)).toBeGreaterThanOrEqual(560);
  expect(detail.assets, JSON.stringify(detail)).toBeGreaterThan(500);
  expect(detail.art, JSON.stringify(detail)).toBeGreaterThan(10);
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
