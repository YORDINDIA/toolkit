// Document title follows client-side navigation and matches the build title for each route.
// Needs a built dist (npm run build). The Playwright webServer serves it.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { expect, test, type Page } from "@playwright/test";

const TITLE = /<title>([\s\S]*?)<\/title>/i;

function decodeEntities(value: string): string {
  return value.replace(/&quot;/g, '"').replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
}

/** The <title> in the static HTML that the build wrote for this path. */
async function buildTitleFor(page: Page, path: string): Promise<string> {
  const response = await page.request.get(path);
  expect(response.status(), `${path} status`).toBe(200);
  const match = TITLE.exec(await response.text());
  expect(match, `${path} has a <title>`).not.toBeNull();
  return decodeEntities(match![1]);
}

/** The <title> in dist/404.html, which GitHub Pages serves for unknown paths. */
function notFoundBuildTitle(): string {
  const match = TITLE.exec(readFileSync(join(process.cwd(), "dist", "404.html"), "utf8"));
  if (!match) throw new Error("dist/404.html has no <title> element");
  return decodeEntities(match[1]);
}

async function openHome(page: Page) {
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expect(page.locator('[data-qa="app-shell"]')).toBeVisible();
}

async function expectDocumentTitle(page: Page, expected: string) {
  await expect.poll(() => page.title(), { message: `document.title should be "${expected}"` }).toBe(expected);
}

async function openCategoryFromRail(page: Page, label: string) {
  await page.locator("aside.rail button.rail-item", { hasText: label }).first().click();
}

async function openToolFromPalette(page: Page, name: string) {
  await page.locator(".search-pill").click();
  const dialog = page.getByRole("dialog");
  await dialog.locator("input").first().fill(name);
  await dialog.getByRole("option", { name: new RegExp(name) }).first().click();
}

async function openFooterLink(page: Page, label: string) {
  await page.getByRole("button", { name: label, exact: true }).first().click();
}

async function switchLocale(page: Page, label: RegExp) {
  await page.locator(".lang-picker > button").click();
  await page.getByRole("menuitemradio", { name: label }).click();
}

/**
 * No in-app link reaches an unknown path, so this step runs the same pushState and
 * popstate sequence that the app navigate() uses. It does not call page.goto.
 */
async function enterUnknownPathInApp(page: Page, path: string) {
  await page.evaluate((target) => {
    window.history.pushState({}, "", target);
    window.dispatchEvent(new PopStateEvent("popstate"));
  }, path);
}

test.describe("document title follows client-side navigation", () => {
  test("home", async ({ page }) => {
    await openHome(page);
    await openCategoryFromRail(page, "Images");
    await page.locator(".rail__brand").click();
    await expectDocumentTitle(page, await buildTitleFor(page, "/"));
  });

  test("category /images/", async ({ page }) => {
    await openHome(page);
    await openCategoryFromRail(page, "Images");
    await expect(page).toHaveURL(/\/images\/?$/);
    await expectDocumentTitle(page, await buildTitleFor(page, "/images/"));
  });

  test("tool /tools/word-counter/", async ({ page }) => {
    await openHome(page);
    await openToolFromPalette(page, "Word Counter");
    await expect(page).toHaveURL(/\/tools\/word-counter\/?$/);
    await expectDocumentTitle(page, await buildTitleFor(page, "/tools/word-counter/"));
  });

  test("info page /privacy/", async ({ page }) => {
    await openHome(page);
    await openFooterLink(page, "Privacy");
    await expect(page).toHaveURL(/\/privacy\/?$/);
    await expectDocumentTitle(page, await buildTitleFor(page, "/privacy/"));
  });

  test("settings /settings/", async ({ page }) => {
    await openHome(page);
    await openFooterLink(page, "Settings");
    await expect(page).toHaveURL(/\/settings\/?$/);
    await expectDocumentTitle(page, await buildTitleFor(page, "/settings/"));
  });

  test("non-English tool /zh/tools/word-counter/", async ({ page }) => {
    await openHome(page);
    await switchLocale(page, /中文/);
    await expect(page).toHaveURL(/\/zh\/?$/);
    await openToolFromPalette(page, "Word Counter");
    await expect(page).toHaveURL(/\/zh\/tools\/word-counter\/?$/);
    await expectDocumentTitle(page, await buildTitleFor(page, "/zh/tools/word-counter/"));
  });

  test("unknown path shows the not-found title that dist/404.html carries", async ({ page }) => {
    await openHome(page);
    await enterUnknownPathInApp(page, "/this-route-does-not-exist/");
    await expect(page.locator("h1")).toHaveText("Page not found");
    expect(notFoundBuildTitle()).toBe("Page not found — ToolKit");
    await expectDocumentTitle(page, notFoundBuildTitle());
  });

  test("back and forward keep the title in sync", async ({ page }) => {
    await openHome(page);
    const home = await buildTitleFor(page, "/");
    const images = await buildTitleFor(page, "/images/");
    const tool = await buildTitleFor(page, "/tools/word-counter/");

    await openCategoryFromRail(page, "Images");
    await expectDocumentTitle(page, images);
    await openToolFromPalette(page, "Word Counter");
    await expectDocumentTitle(page, tool);

    await page.goBack();
    await expectDocumentTitle(page, images);
    await page.goBack();
    await expectDocumentTitle(page, home);
    await page.goForward();
    await expectDocumentTitle(page, images);
    await page.goForward();
    await expectDocumentTitle(page, tool);
  });
});
