// Not-found view and absolute asset paths.
// Needs a built dist (npm run build). The Playwright webServer serves it.
import { expect, test } from "@playwright/test";

const DEEP_ROUTE = "/zh/tools/word-counter/"; // three levels deep
const UNKNOWN_ROUTE = "/this-route-does-not-exist/";
const ASSET_PATH = /\/(assets|art)\/|\/favicon\.svg$|\/sw\.js$/;

test.describe("not-found view", () => {
  test("unknown URL shows one h1, one main, the art, and home and browse links", async ({ page }) => {
    await page.goto(UNKNOWN_ROUTE, { waitUntil: "domcontentloaded" });
    await expect(page.locator("h1")).toHaveCount(1);
    await expect(page.locator("h1")).toHaveText("Page not found");
    await expect(page).toHaveTitle("Page not found — ToolKit");
    await expect(page.locator("main")).toHaveCount(1);
    const art = page.locator('main img[src$="/art/not-found.webp"]');
    await expect(art).toHaveCount(1);
    await expect(art).toHaveAttribute("width", "1152");
    await expect(art).toHaveAttribute("height", "864");
    await expect(art).toHaveAttribute("alt", /.+/);
    await expect(page.locator('main a[href="/"]')).toBeVisible();
    await expect(page.locator('main a[href="/#browse"]')).toBeVisible();
  });

  test("browse link opens the tool map on home", async ({ page }) => {
    await page.goto(UNKNOWN_ROUTE, { waitUntil: "domcontentloaded" });
    await page.locator('main a[href="/#browse"]').click();
    await expect(page).toHaveURL(/\/#browse$/);
    await expect(page.locator("#browse")).toBeAttached();
  });
});

test.describe("unknown tool slugs", () => {
  for (const [path, title, homeHref, docTitle] of [
    ["/tools/does-not-exist/", "Page not found", "/", "Page not found — ToolKit"],
    ["/ja/tools/does-not-exist/", "ページが見つかりません", "/ja", "Page not found — ToolKit"],
  ] as const) {
    test(`${path} shows the not-found view with a home link`, async ({ page }) => {
      await page.goto(path, { waitUntil: "domcontentloaded" });
      await expect(page.locator("h1")).toHaveText(title);
      await expect(page).toHaveTitle(docTitle);
      await expect(page.locator(`main a[href="${homeHref}"]`)).toBeVisible();
    });
  }

  test("a real tool slug still renders the workspace", async ({ page }) => {
    await page.goto("/tools/word-counter/", { waitUntil: "domcontentloaded" });
    await expect(page.locator("h1").first()).toHaveText(/word counter/i);
    await expect(page.locator("main section.not-found")).toHaveCount(0);
  });
});

test.describe("absolute asset paths", () => {
  test("generated HTML uses root-relative asset and favicon paths at depth three", async ({ page }) => {
    await page.goto(DEEP_ROUTE, { waitUntil: "domcontentloaded" });
    const html = await (await page.request.get(DEEP_ROUTE)).text();
    const values = [...html.matchAll(/\b(?:src|href)="([^"]*)"/g)].map((m) => m[1]);
    const assetRefs = values.filter((value) => /(assets|art)\/|sw\.js|favicon\.svg/.test(value));
    expect(assetRefs.length, "asset references in the served HTML").toBeGreaterThan(0);
    expect(assetRefs.filter((value) => !value.startsWith("/")), "relative asset references in the served HTML").toEqual([]);
    await expect(page.locator('link[rel="icon"]')).toHaveAttribute("href", "/art/favicon.svg");
  });

  test("every asset requested by a route three levels deep returns 200", async ({ page }) => {
    const requested = new Set<string>();
    const statuses = new Map<string, number>();
    const failed: string[] = [];
    page.on("request", (request) => {
      if (ASSET_PATH.test(new URL(request.url()).pathname)) requested.add(request.url());
    });
    page.on("response", (response) => {
      if (ASSET_PATH.test(new URL(response.url()).pathname)) statuses.set(response.url(), response.status());
    });
    page.on("requestfailed", (request) => {
      if (ASSET_PATH.test(new URL(request.url()).pathname)) failed.push(request.url());
    });
    await page.goto(DEEP_ROUTE, { waitUntil: "load" });
    await expect(page.locator("h1").first()).toBeVisible();
    await page.waitForLoadState("networkidle");
    expect(requested.size, "asset requests").toBeGreaterThan(0);
    expect(failed, "failed asset requests").toEqual([]);
    const notOk = [...requested].filter((url) => statuses.get(url) !== 200).map((url) => `${url} -> ${statuses.get(url) ?? "no response"}`);
    expect(notOk, "asset requests that did not return 200").toEqual([]);
  });
});
