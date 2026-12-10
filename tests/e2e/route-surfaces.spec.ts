import { expect, test } from "@playwright/test";

test.describe("route-local tool surfaces", () => {
  // Measure document-initiated imports independently of the service worker's
  // separate offline installation, which still precaches all built chunks.
  test.use({ serviceWorkers: "block" });

  test("home is interactive without fetching optional custom surface chunks", async ({ page }) => {
    const requests: string[] = [];
    page.on("request", (request) => {
      const path = new URL(request.url()).pathname;
      if (/(?:\.surface-|\/surface-manifest\.generated-)/.test(path)) requests.push(path);
    });
    await page.goto("/");
    await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
    await page.keyboard.press("ControlOrMeta+k");
    await expect(page.getByRole("dialog")).toBeVisible();
    expect(requests).toEqual([]);
  });

  test("a delayed custom surface does not prevent leaving or restoring the route", async ({ page }) => {
    let release!: () => void;
    const delay = new Promise<void>((resolve) => { release = resolve; });
    const surfacePath = /\/assets\/diff-checker\.surface-[^/]+\.js$/;
    await page.route(surfacePath, async (route) => {
      await delay;
      await route.continue();
    });
    const requested = page.waitForRequest(surfacePath);
    try {
      await page.goto("/tools/text-diff/", { waitUntil: "domcontentloaded" });
      await requested;
      await expect(page.locator('[data-qa="app-shell"]')).toBeVisible();
      await expect(page.getByRole("region", { name: "Diff Checker" })).toHaveCount(0);
      await page.locator(".rail").getByRole("button", { name: "Home", exact: true }).click();
      await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
    } finally {
      release();
    }
    await page.goBack();
    await expect(page.getByRole("region", { name: "Diff Checker" })).toBeVisible();
    await page.goForward();
    await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
    await expect(page.getByRole("region", { name: "Diff Checker" })).toHaveCount(0);
  });

  test("a dropped file survives from home to a lazily loaded custom surface", async ({ page }) => {
    await page.goto("/");
    await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
    await page.evaluate(() => {
      const dataTransfer = new DataTransfer();
      dataTransfer.items.add(new File(['{"local":true}'], "handoff.json", { type: "application/json" }));
      document.querySelector('[data-qa="universal-drop"]')?.dispatchEvent(
        new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer }),
      );
    });
    await page.locator(".recommend-list").getByRole("button", { name: /JSON Studio/ }).click();
    const surface = page.getByRole("region", { name: "JSON Studio" });
    await expect(surface).toBeVisible();
    await expect(surface.locator("textarea").first()).toHaveValue('{"local":true}');
  });

  test("every supported locale can open the actual tool surface", async ({ page }) => {
    for (const locale of ["en", "zh", "ja", "es", "fr", "de", "hi", "ar"]) {
      await page.goto(`${locale === "en" ? "" : `/${locale}`}/tools/text-diff/`, { waitUntil: "domcontentloaded" });
      await expect(page.locator("html")).toHaveAttribute("lang", locale === "zh" ? "zh-CN" : locale);
      await expect(page.locator("html")).toHaveAttribute("dir", locale === "ar" ? "rtl" : "ltr");
      await expect(page.getByRole("region", { name: "Diff Checker" })).toBeVisible();
    }
  });

  test("a failed surface import keeps the generic workspace available", async ({ page }) => {
    await page.route(/\/assets\/diff-checker\.surface-[^/]+\.js$/, (route) => route.abort());
    await page.goto("/tools/text-diff/");
    await expect(page.getByRole("heading", { name: "Text Diff", exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Diff Checker" })).toHaveCount(0);
    await expect(page.locator('[data-qa="tool-input"]')).toBeVisible();
  });
});

test("first service worker installation makes a not-yet-visited RTL tool surface usable offline", async ({ page, context }) => {
  test.setTimeout(180000);
  await page.goto("/");
  await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
  await expect.poll(
    () => page.evaluate(() => Boolean(navigator.serviceWorker?.controller)),
    { timeout: 120000, intervals: [500, 1000] },
  ).toBe(true);

  await context.setOffline(true);
  try {
    await page.goto("/ar/tools/text-diff/", { waitUntil: "domcontentloaded" });
    await expect(page.locator("html")).toHaveAttribute("dir", "rtl");
    await expect(page.locator("html")).toHaveAttribute("lang", "ar");
    const surface = page.getByRole("region", { name: "Diff Checker" });
    await expect(surface).toBeVisible();
    await surface.locator("textarea").nth(0).fill("قبل");
    await surface.locator("textarea").nth(1).fill("بعد");
    const worker = page.waitForEvent("worker");
    await surface.locator(".dsh-feature-toolbar button").first().click();
    await worker;
    await expect(page.locator(".tool-status__state")).toContainText("تم");
  } finally {
    await context.setOffline(false);
  }
});
