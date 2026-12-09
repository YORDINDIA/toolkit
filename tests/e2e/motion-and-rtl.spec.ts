import { expect, test, type Page } from "@playwright/test";
import { asFilePayload, type Fixture } from "./utils";

/** Uncompressed 4500x3000 24-bit BMP (about 40 MB, under the 50 MB setInputFiles limit). Large enough that image-convert runs for a sampleable time. */
function bmpFixture(name = "large.bmp"): Fixture {
  const width = 4500;
  const height = 3000;
  const rowSize = width * 3;
  const pixelBytes = rowSize * height;
  const buffer = Buffer.alloc(54 + pixelBytes);
  buffer.write("BM", 0, "ascii");
  buffer.writeUInt32LE(buffer.length, 2);
  buffer.writeUInt32LE(54, 10);
  buffer.writeUInt32LE(40, 14);
  buffer.writeInt32LE(width, 18);
  buffer.writeInt32LE(height, 22);
  buffer.writeUInt16LE(1, 26);
  buffer.writeUInt16LE(24, 28);
  buffer.writeUInt32LE(pixelBytes, 34);
  buffer.writeInt32LE(2835, 38);
  buffer.writeInt32LE(2835, 42);
  for (let index = 54; index < buffer.length; index += 1) buffer[index] = (index * 31) & 0xff;
  return { name, mimeType: "image/bmp", buffer };
}

/** Load the large BMP into the image-convert tool. Does not click Run. */
async function prepareImageConvert(page: Page) {
  await page.goto("/tools/image-convert/", { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
  await page.waitForTimeout(600);
  const fileTab = page.locator('[data-qa="tool-tab-files"]');
  if (await fileTab.count()) await fileTab.click();
  const chooser = page.locator('[data-qa="tool-file-input"]').first();
  await expect(chooser).toHaveCount(1);
  await chooser.setInputFiles(asFilePayload(bmpFixture()));
}

/** Start a real image-convert run through the tool UI and leave it in flight or done. */
async function startImageConvertRun(page: Page) {
  await prepareImageConvert(page);
  await page.locator('[data-qa="tool-run"]').first().click();
}

/**
 * Sample the real progress bar inside the page, once per animation frame.
 * Call before clicking Run so the first frames are captured.
 * Stops when the bar has gone after at least one sample, or after 1 second.
 */
function sampleRunningBar(page: Page) {
  return page.evaluate(() => new Promise<{ width: number; samples: Array<{ x: number; anim: string }> }>((resolve) => {
    const samples: Array<{ x: number; anim: string }> = [];
    let width = 0;
    const start = performance.now();
    const step = () => {
      const el = document.querySelector(".workspace-progress .progress-fill") as HTMLElement | null;
      if (el) {
        const rect = el.getBoundingClientRect();
        width = rect.width;
        samples.push({ x: rect.x, anim: getComputedStyle(el).animationName });
      } else if (samples.length > 0) {
        resolve({ width, samples });
        return;
      }
      if (performance.now() - start > 1000) {
        resolve({ width, samples });
        return;
      }
      requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }));
}

async function openPage(page: Page, path: string) {
  await page.goto(path, { waitUntil: "domcontentloaded" });
  await expect(page.locator("h1").first()).toBeVisible();
}

test.describe("reduced motion", () => {
  test.use({ reducedMotion: "reduce" });

  test("OS setting reaches the document root", async ({ page }) => {
    await openPage(page, "/");
    await expect(page.locator("html")).toHaveAttribute("data-reduced-motion", "true");
  });

  test("hover lift and folder tilt produce no transform", async ({ page }) => {
    await openPage(page, "/");
    const button = page.locator(".btn:visible").first();
    await button.hover();
    await expect.poll(() => button.evaluate((el) => getComputedStyle(el).transform)).toBe("none");

    const card = page.locator(".folder-card:visible").first();
    await card.hover();
    await page.waitForTimeout(400);
    const transforms = await card.evaluate((el) => ({
      card: getComputedStyle(el).transform,
      face: getComputedStyle(el.querySelector(".folder__face") ?? el).transform,
    }));
    expect(transforms).toEqual({ card: "none", face: "none" });
  });

  test("ready mark is still and has no ring", async ({ page }) => {
    await startImageConvertRun(page);
    const mark = page.locator('[data-qa="tool-status"] .pulse-dot--once');
    await expect(mark).toBeVisible({ timeout: 30000 });
    const style = await mark.evaluate((el) => {
      const computed = getComputedStyle(el);
      return { animation: computed.animationName, transition: computed.transitionProperty, shadow: computed.boxShadow };
    });
    expect(style.animation).toBe("none");
    expect(style.transition).toBe("none");
    expect(style.shadow).toBe("none");
  });

  test("progress bar stays visible and does not move", async ({ page }) => {
    await prepareImageConvert(page);
    const sampled = sampleRunningBar(page);
    await page.locator('[data-qa="tool-run"]').first().click();
    const { width, samples } = await sampled;
    const xs = samples.map((sample) => sample.x);
    console.log(`REDUCE width=${width} x=[${xs.join(",")}] anim=[${samples.map((sample) => sample.anim).join(",")}]`);
    expect(samples.length, "bar sampled while running").toBeGreaterThanOrEqual(2);
    expect(width).toBeGreaterThan(0);
    expect(samples.every((sample) => sample.anim === "none"), "animation-name stays none").toBe(true);
    expect(new Set(xs).size, `x values: ${xs.join(",")}`).toBe(1);
  });
});

test.describe("motion follows the OS setting", () => {
  test.use({ reducedMotion: "no-preference" });

  test("hover lift moves the button", async ({ page }) => {
    await openPage(page, "/");
    const button = page.locator(".btn:visible").first();
    await button.hover();
    await page.waitForTimeout(400);
    const transform = await button.evaluate((el) => getComputedStyle(el).transform);
    expect(transform).not.toBe("none");
  });

  test("a change to the OS setting updates the document", async ({ page }) => {
    await openPage(page, "/");
    await expect(page.locator("html")).not.toHaveAttribute("data-reduced-motion", "true");
    await page.emulateMedia({ reducedMotion: "reduce" });
    await expect(page.locator("html")).toHaveAttribute("data-reduced-motion", "true");
  });

  test("ready mark animates when motion is allowed", async ({ page }) => {
    await startImageConvertRun(page);
    const mark = page.locator('[data-qa="tool-status"] .pulse-dot--once');
    await expect(mark).toBeVisible({ timeout: 30000 });
    const animation = await mark.evaluate((el) => getComputedStyle(el).animationName);
    expect(animation).not.toBe("none");
  });

  test("progress bar animates when motion is allowed", async ({ page }) => {
    await prepareImageConvert(page);
    const sampled = sampleRunningBar(page);
    await page.locator('[data-qa="tool-run"]').first().click();
    const { width, samples } = await sampled;
    const xs = samples.map((sample) => sample.x);
    console.log(`NO-PREFERENCE width=${width} x=[${xs.join(",")}] anim=[${samples.map((sample) => sample.anim).join(",")}]`);
    expect(samples.length, "bar sampled while running").toBeGreaterThanOrEqual(2);
    expect(width).toBeGreaterThan(0);
    const moved = new Set(xs).size > 1 || samples.some((sample) => sample.anim !== "none");
    expect(moved, `x values: ${xs.join(",")}`).toBe(true);
  });
});

test.describe("right-to-left locale", () => {
  test("Arabic sets dir and mirrors directional icons", async ({ page }) => {
    await openPage(page, "/ar/");
    await expect(page.locator("html")).toHaveAttribute("dir", "rtl");
    const scale = await page.locator(".icon-flip").first().evaluate((el) => getComputedStyle(el).getPropertyValue("scale"));
    expect(scale).toMatch(/^-1/);
  });

  test("English keeps dir ltr and leaves icons unmirrored", async ({ page }) => {
    await openPage(page, "/");
    await expect(page.locator("html")).toHaveAttribute("dir", "ltr");
    const scale = await page.locator(".icon-flip").first().evaluate((el) => getComputedStyle(el).getPropertyValue("scale"));
    expect(scale).toBe("none");
  });
});
