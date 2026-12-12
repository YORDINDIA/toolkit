import { statSync } from "node:fs";
import { expect, test } from "@playwright/test";
import { pngFixture } from "./utils";

test("cold direct link to word counter shows controls", async ({ page }) => {
  await page.goto("/tools/word-counter/");
  await expect(page.locator('[data-qa="tool-input"]')).toBeVisible({ timeout: 10000 });
});

test("cold direct link to password generator shows controls", async ({ page }) => {
  await page.goto("/tools/password-generator/");
  await expect(page.locator('[data-qa="feature-secret"]')).toBeVisible({ timeout: 10000 });
});

test("delayed password surface chunk falls back to a usable workspace", async ({ page }) => {
  test.setTimeout(60000);
  let release!: () => void;
  const delay = new Promise<void>((resolve) => { release = resolve; });
  const surfacePath = /\/assets\/password-generator\.surface-[^/]+\.js$/;
  await page.route(surfacePath, async (route) => {
    await delay;
    await route.continue();
  });
  try {
    await page.goto("/tools/password-generator/", { waitUntil: "domcontentloaded" });
    await expect(page.locator('[data-qa="app-shell"]')).toBeVisible();
    // The timeout fallback shows the generic workspace while the chunk is
    // still delayed, instead of staying on "Opening local tools...".
    await expect(page.getByRole("heading", { name: "Password Generator", exact: true })).toBeVisible({ timeout: 15000 });
    await expect(
      page.locator('[data-qa="feature-secret"]').or(page.locator('[data-qa="tool-run"]')),
    ).toBeVisible();
  } finally {
    release();
  }
});

test("aborted password surface chunk falls back to the generic workspace", async ({ page }) => {
  await page.route(/\/assets\/password-generator\.surface-[^/]+\.js$/, (route) => route.abort());
  await page.goto("/tools/password-generator/");
  await expect(page.getByRole("heading", { name: "Password Generator", exact: true })).toBeVisible({ timeout: 10000 });
  await expect(page.locator('[data-qa="tool-run"]')).toBeVisible();
});

test("unmigrated file-body rows in IndexedDB do not block boot", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator('[data-qa="universal-drop"]')).toBeVisible();
  await page.evaluate(async () => {
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const req = indexedDB.open("everything-local", 3);
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(["files", "kv"], "readwrite");
      tx.objectStore("files").put({
        key: "old-1",
        value: { id: "old-1", name: "old.png", size: 1234, type: "image/png", kind: "image", format: "png", toolId: "image-compress", openedAt: 1, blob: new Blob(["x"]) },
      });
      tx.objectStore("kv").delete("migration:file-bodies-v1");
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
    db.close();
  });
  await page.goto("/tools/word-counter/");
  await expect(page.locator('[data-qa="tool-input"]')).toBeVisible({ timeout: 10000 });
});

test("Ctrl+K palette input is focused and accepts typing", async ({ page }) => {
  await page.goto("/tools/word-counter/");
  await expect(page.locator('[data-qa="tool-input"]')).toBeVisible();
  await page.keyboard.press("ControlOrMeta+k");
  const dialog = page.locator('[data-qa="palette"]');
  await expect(dialog).toBeVisible();
  const input = dialog.getByRole("textbox");
  await expect(input).toBeFocused();
  await input.fill("passw");
  await expect(dialog.getByRole("option", { name: /password generator/i })).toBeVisible();
});

test("tiny PNG compression never returns a larger file", async ({ page }) => {
  test.setTimeout(60000);
  await page.goto("/tools/image-compress/");
  await expect(page.locator(".image-compress")).toBeVisible();
  const b64 = await page.evaluate(async () => {
    const canvas = document.createElement("canvas");
    canvas.width = 320;
    canvas.height = 240;
    const ctx = canvas.getContext("2d")!;
    // Diagonal stripes: identical rows compress tiny as PNG, costly as JPEG.
    for (let y = 0; y < 240; y += 1) {
      for (let x = 0; x < 320; x += 1) {
        ctx.fillStyle = (x + y) % 16 < 8 ? "#2e8f96" : "#ff7a45";
        ctx.fillRect(x, y, 1, 1);
      }
    }
    const blob = await new Promise<Blob>((resolve) => canvas.toBlob((b) => resolve(b!), "image/png"));
    const bytes = new Uint8Array(await blob.arrayBuffer());
    let binary = "";
    bytes.forEach((b) => { binary += String.fromCharCode(b); });
    return btoa(binary);
  });
  const buffer = Buffer.from(b64, "base64");
  await page.locator('.image-compress input[type="file"]').setInputFiles({ name: "tiny.png", mimeType: "image/png", buffer });
  await page.locator(".image-compress .pane__actions .btn--primary").click();
  const sizes = page.locator(".metadata-grid dd");
  await expect(sizes.first()).toBeVisible({ timeout: 15000 });
  const texts = await sizes.allTextContents();
  // "Same as source" keeps PNG for a PNG input instead of forcing JPEG.
  expect(texts[3]).toContain("PNG");
  const parse = (s: string) => {
    const m = /([\d.]+)\s*(B|KB|MB)/.exec(s);
    if (!m) return 0;
    const v = Number(m[1]);
    return m[2] === "KB" ? v * 1024 : m[2] === "MB" ? v * 1024 * 1024 : v;
  };
  expect(parse(texts[1]), `compressed ${texts[1]} must be <= original ${texts[0]}`).toBeLessThanOrEqual(parse(texts[0]));
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.locator(".image-compress .output-actions .btn--primary").click(),
  ]);
  expect(download.suggestedFilename()).toMatch(/\.png$/);
  const path = await download.path();
  expect(path).toBeTruthy();
  expect(statSync(path!).size).toBeLessThanOrEqual(buffer.length);
});

test("image optimizer stays WebP for a PNG input", async ({ page }) => {
  await page.goto("/tools/image-optimizer/");
  await expect(page.locator(".image-compress")).toBeVisible();
  await page.locator('.image-compress input[type="file"]').setInputFiles(pngFixture("tiny.png"));
  // Source-format derivation must not override the optimizer's strict WebP.
  await expect(page.locator(".image-compress select.field")).toHaveValue("webp");
});
