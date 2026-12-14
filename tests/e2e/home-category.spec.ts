import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { expect, test, type Page } from "@playwright/test";
import { CATEGORY_META, toolsForCategory } from "../../src/core/registry";

const DESKTOP = { width: 1440, height: 900 };
const PHONE = { width: 390, height: 844 };
const SHOT_DIR = join(process.cwd(), "tests/e2e/.results/home-category-shots");
const FOLDER_COUNT = CATEGORY_META.filter((category) => category.count > 0).length;
const LOCALE_PATHS = [["en", "/"], ["ar", "/ar/"]] as const;

async function ready(page: Page, path: string) {
  await page.goto(path, { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
}

async function boxOf(page: Page, selector: string) {
  const box = await page.locator(selector).first().boundingBox();
  if (!box) throw new Error(`no box for ${selector}`);
  return box;
}

test.describe("home", () => {
  for (const viewport of [DESKTOP, PHONE]) {
    for (const [lang, path] of LOCALE_PATHS) {
      test(`drop card bottom is above the fold in ${lang} at ${viewport.width}x${viewport.height}`, async ({ page }) => {
        await page.setViewportSize(viewport);
        await ready(page, path);
        const drop = await boxOf(page, '[data-qa="universal-drop"]');
        const bottom = drop.y + drop.height;
        test.info().annotations.push({ type: "drop-card-bottom", description: `${lang} ${viewport.width}x${viewport.height}: ${Math.round(bottom)}px` });
        expect(bottom, "drop card bottom").toBeLessThanOrEqual(viewport.height);
        const tabs = await page.locator(".bottom-tabs").boundingBox();
        const firstTool = await boxOf(page, ".quick-grid button");
        expect(firstTool.y + firstTool.height, "first quick action fits above navigation").toBeLessThan(tabs?.y ?? viewport.height);
      });
    }
  }

  test("quick and folder rows do not scroll sideways at 390 px", async ({ page }) => {
    await page.setViewportSize(PHONE);
    await ready(page, "/");
    for (const selector of [".quick-grid", ".folder-grid"]) {
      const info = await page.locator(selector).first().evaluate((node) => ({
        scrollWidth: node.scrollWidth,
        clientWidth: node.clientWidth,
        overflowX: getComputedStyle(node).overflowX,
      }));
      expect(info.scrollWidth, `${selector} scrollWidth`).toBeLessThanOrEqual(info.clientWidth + 1);
      expect(["auto", "scroll"], `${selector} overflow-x`).not.toContain(info.overflowX);
    }
  });

  test("saving a first favorite keeps focus and promotes it on the next visit", async ({ page }) => {
    await page.setViewportSize(PHONE);
    await ready(page, "/");
    const suggestion = page.locator(".your-tools .chip").first();
    const name = (await suggestion.innerText()).trim();
    await suggestion.focus();
    await page.keyboard.press("Enter");
    await expect(suggestion).toHaveAttribute("aria-pressed", "true");
    await expect(suggestion).toBeFocused();
    await page.reload();
    await expect(page.locator(".your-tools")).toContainText(name);
    const saved = await boxOf(page, ".your-tools");
    expect(saved.y).toBeLessThan((await boxOf(page, ".quick-grid")).y);
  });

  test("no Swipe copy in en", async ({ page }) => {
    await ready(page, "/");
    const text = await page.locator("body").innerText();
    expect(text).not.toMatch(/swipe/i);
  });

  test("Browse button targets the tools directory and carries the public count", async ({ page }) => {
    await ready(page, "/");
    const browse = page.locator(".hero__actions a").first();
    await expect(browse).toHaveAttribute("href", "#browse");
    await expect(page.locator("#browse")).toBeAttached();
    await expect(browse).toContainText("546");
    await expect(page.locator("main")).toContainText("546");
    await browse.click();
    const toolbar = await boxOf(page, "main > header");
    await expect.poll(async () => (await boxOf(page, "#browse")).y)
      .toBeGreaterThanOrEqual(toolbar.y + toolbar.height);
    await expect(page.locator("#browse h2")).toBeInViewport();
  });

  test("each category appears once inside main, and there is no chip row", async ({ page }) => {
    await ready(page, "/");
    const titles = await page.locator("main .folder-card .tile-title, main h3").allTextContents();
    expect(titles.length).toBe(FOLDER_COUNT);
    expect(new Set(titles).size, `duplicate folder titles: ${titles.join(", ")}`).toBe(titles.length);
    await expect(page.locator("main .chip-row")).toHaveCount(0);
  });

  test("folder counts sum to the cross-listed total and carry the note", async ({ page }) => {
    await ready(page, "/");
    const counts = (await page.locator(".folder-card__foot .tnum").allTextContents()).map(Number);
    expect(counts.length).toBe(FOLDER_COUNT);
    const sum = CATEGORY_META.reduce((total, category) => total + toolsForCategory(category.id).length, 0);
    expect(counts.reduce((total, value) => total + value, 0)).toBe(sum);
    await expect(page.locator("main")).toContainText("A tool can appear in more than one folder.");
  });

  test("dark theme applies the dark class", async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await ready(page, "/");
    await page.locator('[data-qa="theme-toggle"]').click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
    await expect(page.locator("html.dark")).toHaveCount(1);
    await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
  });

  test("career is absent from main, rail, breadcrumb and command palette", async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await ready(page, "/");
    await expect(page.locator("main")).toHaveCount(1);
    expect(await page.locator("main").innerText()).not.toMatch(/\bCareer\b/);
    expect(await page.locator(".rail").innerText()).not.toMatch(/Career/);
    await expect(page.locator(".breadcrumbs")).toHaveCount(1);
    expect(await page.locator(".breadcrumbs").innerText()).not.toMatch(/Career/);
    await page.keyboard.press("ControlOrMeta+k");
    const palette = page.locator('[data-qa="palette"]');
    await expect(palette).toBeVisible();
    expect(await palette.innerText()).not.toMatch(/\bCareer\b/);
  });

  test("career is absent from the mobile drawer", async ({ page }) => {
    await page.setViewportSize(PHONE);
    await ready(page, "/");
    await page.locator(".menu-trigger").click();
    const drawer = page.locator(".drawer");
    await expect(drawer).toBeVisible();
    expect(await drawer.innerText()).not.toMatch(/\bCareer\b/);
  });
});

test("/career/ shows an empty-state heading", async ({ page }) => {
  await ready(page, "/career/");
  await expect(page.locator(".empty-state [role='heading']")).toHaveText("This folder is reserved");
});

test.describe("images directory", () => {
  for (const viewport of [DESKTOP, PHONE]) {
    test(`directory toolbar starts above the fold at ${viewport.width}x${viewport.height}`, async ({ page }) => {
      await page.setViewportSize(viewport);
      await ready(page, "/images/");
      const bar = await boxOf(page, ".directory__bar");
      expect(bar.y, "toolbar top").toBeLessThan(viewport.height);
    });
  }

  test("no input-kind chip shows a count of 0", async ({ page }) => {
    await ready(page, "/images/");
    const counts = await page.locator(".directory__chips .chip .faint").allTextContents();
    expect(counts.length).toBeGreaterThan(1);
    expect(counts).not.toContain("0");
  });

  test("name ascending sort is A to Z", async ({ page }) => {
    await ready(page, "/images/");
    await page.getByRole("button", { name: "A to Z", exact: true }).click();
    const names = await page.locator(".directory__list .tool-row__title").evaluateAll((nodes) =>
      nodes.map((node) => node.firstChild?.textContent ?? ""));
    expect(names.length).toBeGreaterThan(10);
    expect(names).toEqual([...names].sort((a, b) => a.localeCompare(b, undefined, { numeric: true })));
  });

  test("recently used sort lists the newest tool first", async ({ page }) => {
    await ready(page, "/images/");
    const rows = page.locator(".directory__list .tool-row__main");
    const nameAt = (index: number) => rows.nth(index).locator(".tool-row__title").evaluate((node) => node.firstChild?.textContent ?? "");
    const older = await nameAt(3);
    await rows.nth(3).click();
    await expect(page.locator("h1").first()).toBeVisible();
    await ready(page, "/images/");
    const newer = await nameAt(7);
    await rows.nth(7).click();
    await expect(page.locator("h1").first()).toBeVisible();
    await ready(page, "/images/");
    await page.getByRole("button", { name: "Recently used", exact: true }).click();
    const names = await page.locator(".directory__list .tool-row__title").evaluateAll((nodes) =>
      nodes.map((node) => node.firstChild?.textContent ?? ""));
    expect(names[0]).toBe(newer);
    expect(names[1]).toBe(older);
  });
});

test.describe("screenshots", () => {
  test.beforeAll(() => {
    mkdirSync(SHOT_DIR, { recursive: true });
  });
  const sizes = [
    ["390", 390, 844],
    ["768", 768, 1024],
    ["1440", 1440, 900],
  ] as const;
  for (const lang of ["en", "ar"]) {
    for (const [label, width, height] of sizes) {
      for (const [pageName, path] of [["home", "/"], ["images", "/images/"]] as const) {
        test(`${lang} ${label} ${pageName}`, async ({ page }) => {
          await page.setViewportSize({ width, height });
          await ready(page, lang === "en" ? path : `/${lang}${path}`);
          await page.screenshot({ path: join(SHOT_DIR, `${lang}-${label}-${pageName}.png`) });
          await page.screenshot({ path: join(SHOT_DIR, `${lang}-${label}-${pageName}-full.png`), fullPage: true });
        });
      }
    }
  }
});
