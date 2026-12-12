import { expect, test } from "@playwright/test";

test("statistics, percentile, and mock data runs complete in one session", async ({ page }) => {
  test.setTimeout(90000);
  const done = page.locator(".tool-status__state");

  await page.goto("/tools/statistics-calculator/");
  await page.locator('[data-qa="tool-input"]').fill("1, 2, 3, 4, 100");
  await page.locator('[data-qa="tool-run"]').click();
  await expect(done).toHaveText("Done", { timeout: 15000 });
  await expect(page.locator('[data-qa="content"]')).toContainText("mean:");

  await page.goto("/tools/percentile-calculator/");
  await page.locator('[data-qa="tool-input"]').fill("1, 2, 3, 4, 100");
  await page.locator('[data-qa="tool-run"]').click();
  await expect(done).toHaveText("Done", { timeout: 15000 });
  await expect(page.locator('[data-qa="content"]')).toContainText("P99:");

  await page.goto("/tools/mock-data-generator/");
  await page.locator('[data-qa="tool-run"]').click();
  await expect(done).toHaveText("Done", { timeout: 15000 });
  await expect(page.locator('[data-qa="content"]')).toContainText("user1@example.com");
});

test("JSONPath tester shows an error for a malformed path", async ({ page }) => {
  await page.goto("/tools/json-path/");
  await expect(page.locator('textarea[aria-label="JSON input"]')).toBeVisible({ timeout: 10000 });
  await page.locator('textarea[aria-label="JSON input"]').fill('{"store":{"books":[{"title":"A"}]}}');
  const pathInput = page.locator('input[placeholder="$.store.books[*].title"]');
  await pathInput.fill("$.store[[[bad");
  await expect(page.locator("main")).toContainText(/JSONPath syntax error/);
  await pathInput.fill("$.store.books[*].title");
  await expect(page.locator("main")).not.toContainText(/JSONPath syntax error/);
});
