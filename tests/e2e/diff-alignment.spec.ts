import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";

test("live Diff Checker retains raw display text, numbering, and export after normalization", async ({ page }) => {
  await page.goto("/tools/text-diff");
  const diff = page.getByRole("region", { name: "Diff Checker" });
  await diff.locator("textarea").nth(0).fill("Alpha  One\nshared\nold");
  await diff.locator("textarea").nth(1).fill("alpha one\nshared\nnew");
  await diff.getByRole("button", { name: /ignore whitespace/i }).click();
  await diff.getByRole("button", { name: /ignore case/i }).click();

  const rows = diff.locator(".preview--diff > div");
  await expect(rows).toHaveCount(4);
  expect(await rows.evaluateAll((nodes) =>
    nodes.map((row) => Array.from(row.children, (cell) => cell.textContent)),
  )).toEqual([
    ["1", "1", " ", "alpha one"],
    ["2", "2", " ", "shared"],
    ["3", "", "-", "old"],
    ["", "3", "+", "new"],
  ]);

  const download = page.waitForEvent("download");
  await diff.getByRole("button", { name: "Download", exact: true }).click();
  const file = await download;
  expect(file.suggestedFilename()).toBe("text-diff.txt");
  expect(await readFile(await file.path(), "utf8")).toBe("  alpha one\n  shared\n- old\n+ new");
});

test("Duplicate Word Finder displays order of adjacent duplicates through the catalog alias", async ({ page }) => {
  await page.goto("/tools/duplicate-word-finder");
  await page.locator("textarea").first().fill("alpha beta BETA alpha alpha gamma gamma");
  await page.getByRole("button", { name: "Run", exact: true }).first().click();
  await expect(page.getByText("beta, alpha, gamma", { exact: false }).last()).toBeVisible();
});
