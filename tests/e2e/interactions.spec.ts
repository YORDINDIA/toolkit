import { expect, test } from "@playwright/test";
import { expectClean, gotoClean, watchErrors } from "./utils";

test("universal drop handles a generated text file", async ({ page }) => {
  const watch = await gotoClean(page, "/", "home");
  await page.waitForTimeout(600);
  await page.evaluate(() => {
    const target = document.querySelector('[data-qa="universal-drop"]') as HTMLElement;
    const transfer = new DataTransfer();
    transfer.items.add(new File(["drop fixture line one\ndrop fixture line two\n"], "dropped-note.txt", { type: "text/plain" }));
    target.dispatchEvent(new DragEvent("dragenter", { bubbles: true, cancelable: true, dataTransfer: transfer }));
    target.dispatchEvent(new DragEvent("dragover", { bubbles: true, cancelable: true, dataTransfer: transfer }));
    target.dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: transfer }));
  });
  await expect(page.locator(".drop-target__main strong, .drop-target > strong").first()).toContainText("1 file ready");
  await expect(page.locator(".detected-list")).toContainText("Text");
  await expect(page.locator(".detected-list")).toContainText("TXT");
  await expect(page.locator(".recommend-list")).toContainText("Text Cleaner");
  await expect(page.locator(".recent-files")).toContainText("dropped-note.txt", { timeout: 15000 });
  expectClean(watch, "universal drop");
});

test("universal drop hands a file to the recommended tool", async ({ page }) => {
  await gotoClean(page, "/");
  await page.evaluate(() => {
    const target = document.querySelector('[data-qa="universal-drop"]') as HTMLElement;
    const transfer = new DataTransfer();
    transfer.items.add(new File(["alpha\nbeta\n"], "handoff.txt", { type: "text/plain" }));
    target.dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: transfer }));
  });
  await expect(page.locator(".recommend-list button", { hasText: "Text Cleaner" }).first()).toBeVisible();
  await page.locator(".recommend-list button", { hasText: "Text Cleaner" }).first().click();
  await expect(page).toHaveURL(/\/tools\/text-cleaner\/?$/);
  // A recommended text tool must be able to consume the handed-off text file.
  await expect(page.locator('[data-qa="tool-input"]')).toHaveValue(/alpha/);
  await page.locator('[data-qa="tool-run"]').first().click();
  await page.waitForFunction(() => {
    const pane = document.querySelector('[data-qa="tool-output"]');
    return Boolean(pane && (pane.querySelector('[data-qa="tool-output-actions"]') || pane.querySelector('[data-qa="tool-error"]')));
  }, null, { timeout: 20000 });
  await expect(page.locator('[data-qa="tool-error"]'), "handed-off text file should run in recommended tool").toHaveCount(0);
  await expect(page.locator('[data-qa="tool-output"]')).toContainText("alpha");
});

test("clipboard paste reaches the universal drop and the tool input", async ({ page, context, baseURL }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"], { origin: new URL(baseURL ?? "http://127.0.0.1:4173").origin });
  const watch = await gotoClean(page, "/");
  await page.evaluate(() => {
    const transfer = new DataTransfer();
    transfer.setData("text/plain", "pasted fixture text");
    document.body.dispatchEvent(new ClipboardEvent("paste", { bubbles: true, cancelable: true, clipboardData: transfer }));
  });
  await expect(page.locator('[data-qa="universal-drop"]')).toContainText("Text ready");
  await expect(page.locator('[data-qa="universal-drop"]')).toContainText("19 characters from your clipboard");

  await page.evaluate(() => navigator.clipboard.writeText("keyboard paste fixture"));
  await page.keyboard.press("ControlOrMeta+V");
  await expect(page.locator('[data-qa="universal-drop"]')).toContainText("22 characters from your clipboard", { timeout: 10000 });

  await page.goto("/tools/text-cleaner/");
  await page.evaluate(() => navigator.clipboard.writeText("second paste fixture"));
  await page.locator("body").click({ position: { x: 2, y: 2 } });
  await page.keyboard.press("ControlOrMeta+V");
  await expect(page.locator('[data-qa="tool-input"]')).toHaveValue("second paste fixture", { timeout: 10000 });
  expectClean(watch, "paste");
});

test("Cmd+K palette supports search, arrow keys, Enter and Escape", async ({ page }) => {
  const watch = await gotoClean(page, "/");
  await page.keyboard.press("ControlOrMeta+K");
  const dialog = page.locator('[data-qa="palette"]');
  await expect(dialog).toBeVisible();
  const input = dialog.locator("input");
  await expect(input).toBeFocused();
  await input.fill("word counter");
  const options = dialog.locator('[data-qa="palette-item"]');
  await expect(options.first()).toContainText("Word Counter");
  const first = await dialog.locator('[aria-selected="true"]').innerText();
  await page.keyboard.press("ArrowDown");
  const second = await dialog.locator('[aria-selected="true"]').innerText();
  expect(second, "ArrowDown changes the active palette item").not.toBe(first);
  await page.keyboard.press("ArrowUp");
  expect(await dialog.locator('[aria-selected="true"]').innerText(), "ArrowUp returns to the first item").toBe(first);
  await page.keyboard.press("ArrowUp");
  await expect(dialog.locator('[aria-selected="true"]')).toHaveCount(1, { timeout: 3000 });
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/tools\/word-counter\/?$/);

  await page.keyboard.press("ControlOrMeta+K");
  await expect(dialog).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  expectClean(watch, "palette");
});

test("Cmd+O opens a chooser on file tools but not on text-only tools", async ({ page }) => {
  await gotoClean(page, "/tools/word-counter/");
  let textChooser = false;
  page.once("filechooser", () => { textChooser = true; });
  await page.keyboard.press("ControlOrMeta+O");
  await page.waitForTimeout(600);
  expect(textChooser, "Cmd+O must not open a chooser on a text-only tool").toBe(false);

  await gotoClean(page, "/tools/image-resize/");
  await page.waitForTimeout(700);
  const chooserPromise = page.waitForEvent("filechooser", { timeout: 4000 }).catch(() => null);
  await page.keyboard.press("ControlOrMeta+O");
  const chooser = await chooserPromise;
  expect(chooser, "Cmd+O must open a file chooser on a file tool").not.toBeNull();
  if (chooser) await chooser.setFiles({ name: "resize.txt", mimeType: "text/plain", buffer: Buffer.from("unused") });
});

for (const [platform, modifier] of [["MacIntel", "⌘"], ["Linux x86_64", "Ctrl"]]) {
  test(`Shift+? shows the ${platform} palette shortcut and Escape closes help`, async ({ page }) => {
    await page.addInitScript((value) => Object.defineProperty(navigator, "platform", { get: () => value }), platform);
    const watch = await gotoClean(page, "/");
    await page.keyboard.press("Shift+Slash");
    const dialog = page.getByRole("dialog", { name: /keyboard shortcuts/i });
    await expect(dialog).toBeVisible();
    const paletteRow = dialog.locator(".shortcut-row").filter({ hasText: "Open the command palette" })
      .filter({ has: page.locator("kbd", { hasText: /^K$/ }) });
    await expect(paletteRow.locator("kbd")).toHaveText([modifier, "K"]);
    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    expectClean(watch, "shortcut dialog");
  });
}

test("favorites and recent tools persist across reload", async ({ page }) => {
  const watch = await gotoClean(page, "/tools/json-studio/");
  const save = page.locator(".tool-hero__actions button", { hasText: /save tool/i });
  await expect(save).toBeVisible();
  await save.click();
  await expect(page.locator(".tool-hero__actions button")).toHaveText(/saved/i);
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator(".tool-hero__actions button")).toHaveText(/saved/i);

  // Open through the UI so the app records a recent tool.
  await page.goto("/");
  await page.locator(".quick-card", { hasText: "Word Counter" }).first().click();
  await expect(page).toHaveURL(/\/tools\/word-counter\/?$/);
  await page.goto("/favorites/");
  await expect(page.locator(".saved-list")).toContainText("JSON Studio");
  await page.goto("/recent/");
  await expect(page.locator(".saved-list")).toContainText("Word Counter");
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator(".saved-list")).toContainText("Word Counter");
  expectClean(watch, "favorites/recent");
});

test("settings controls change theme, sidebar and history", async ({ page }) => {
  const watch = await gotoClean(page, "/settings/");
  await page.locator('[data-qa="theme-option"]', { hasText: "dark" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  await page.reload({ waitUntil: "domcontentloaded" });
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");

  const sidebar = page.getByRole("switch", { name: /show sidebar/i });
  await expect(sidebar).toHaveAttribute("aria-checked", "true");
  await sidebar.click();
  await expect(sidebar).toHaveAttribute("aria-checked", "false");
  await expect(page.locator('[data-qa="app-shell"]')).toHaveClass(/is-rail-collapsed/);

  await page.locator('[data-qa="settings-clear"]').click();
  await expect(page.locator('[data-qa="settings-notice"]')).toContainText("Local history cleared.");

  await page.locator("button", { hasText: "Erase all local data" }).click();
  await expect(page.getByRole("dialog", { name: /erase all local data/i })).toBeVisible();
  await page.locator('[data-qa="erase-keep"]').click();
  await expect(page.getByRole("dialog", { name: /erase all local data/i })).toHaveCount(0);

  await page.locator('[data-qa="theme-option"]', { hasText: "light" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light");
  expectClean(watch, "settings");
});

test("RTL Arabic route renders with rtl direction", async ({ page }) => {
  const watch = await gotoClean(page, "/ar/", "arabic home");
  await expect(page.locator("html")).toHaveAttribute("lang", "ar");
  await expect(page.locator("html")).toHaveAttribute("dir", "rtl");
  const h1 = (await page.locator("h1").first().innerText()).trim();
  expect(h1.length).toBeGreaterThan(0);
  expectClean(watch, "arabic home");
});

const locales = ["en", "zh", "ja", "es", "fr", "de", "hi", "ar"];
for (const locale of locales) {
  test(`locale route /${locale}/ renders`, async ({ page }) => {
    const path = locale === "en" ? "/" : `/${locale}/`;
    const watch = gotoClean(page, path, `locale ${locale}`);
    const w = await watch;
    await expect(page.locator("html")).toHaveAttribute("dir", locale === "ar" ? "rtl" : "ltr");
    expectClean(w, `locale ${locale}`);
  });
}

test("console and page errors stay zero on all inspected interaction routes", async ({ page }) => {
  const watch = watchErrors(page);
  for (const path of ["/", "/tools/http-client/", "/settings/", "/ar/"]) {
    await page.goto(path, { waitUntil: "domcontentloaded" });
    await expect(page.locator("h1").first()).toBeVisible();
  }
  expectClean(watch, "interaction sweep");
});
