import { expect, test } from "@playwright/test";

for (const width of [390, 1440, 1920]) {
  test(`the web toolbar starts at the viewport edge and stays visible at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 800 });
    await page.goto("/");
    const shell = page.locator('[data-qa="app-shell"]');
    const toolbar = shell.locator("main > header");
    await expect(toolbar.locator(".search-pill")).toBeVisible();
    const bounds = await shell.boundingBox();
    expect(bounds?.y).toBe(0);
    expect(bounds?.width).toBe(await page.evaluate(() => document.documentElement.clientWidth));
    expect((await toolbar.boundingBox())?.y).toBe(0);

    await page.evaluate(() => window.scrollTo({ top: 500, behavior: "instant" }));
    await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(0);
    expect((await toolbar.boundingBox())?.y).toBe(0);
  });
}

for (const width of [320, 768]) {
  test(`compact navigation supports keyboard use at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 800 });
    await page.goto("/");
    const menu = page.locator(".menu-trigger");
    await expect(menu).toBeVisible();
    const search = await page.locator(".search-pill").boundingBox();
    expect(search?.width).toBeGreaterThanOrEqual(40);
    await menu.press("Enter");
    const buttons = page.locator(".drawer button");
    await expect(buttons.first()).toBeFocused();
    await page.keyboard.press("Shift+Tab");
    await expect(buttons.last()).toBeFocused();
    await page.keyboard.press("Escape");
    await expect(menu).toBeFocused();
  });
}
