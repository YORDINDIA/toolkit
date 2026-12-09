import { test, expect } from "@playwright/test";

test("English guides are readable without scripts, with real destinations", async ({ browser, baseURL }) => {
  const page = await browser.newPage({ javaScriptEnabled: false, baseURL });
  await page.goto("/");
  const guide = page.getByRole("region", { name: "Text tool guide" });
  await expect(guide.getByRole("link")).toHaveCount(4);
  await guide.getByRole("link", { name: "Word Counter", exact: true }).click();
  await expect(guide).toContainText("3 words, 2 unique words");
  await guide.getByRole("link", { name: "Character Counter" }).click();
  await expect(guide).toContainText("6 UTF-8 bytes");
  await page.close();
});

test("client navigation clears stale or untranslated editorial copy", async ({ page }) => {
  await page.goto("/tools/word-counter/");
  await expect(page.locator('[data-qa="app-shell"]')).toBeVisible();
  const guide = page.getByRole("region", { name: "Text tool guide" });
  await expect(guide).toHaveCount(1);
  for (const path of ["/de/tools/word-counter/", "/settings/", "/tools/line-counter/"]) {
    await page.evaluate((to) => {
      history.pushState({}, "", to);
      dispatchEvent(new PopStateEvent("popstate"));
    }, path);
    if (path.includes("line-counter")) await expect(guide).toContainText("line 3 is the longest");
    else await expect(guide).toHaveCount(0);
  }
});
