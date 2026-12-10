import { expect, test, type BrowserContext, type Page } from "@playwright/test";
import { isSameOriginRequest } from "./utils";

const ORIGIN = "http://127.0.0.1:4173";

function recordRequests(context: BrowserContext, page: Page) {
  const seen: string[] = [];
  const onRequest = (request: { url: () => string }) => seen.push(request.url());
  context.on("request", onRequest);
  page.on("request", onRequest);
  return {
    seen,
    stop: () => {
      context.off("request", onRequest);
      page.off("request", onRequest);
    },
  };
}

function external(seen: string[]): string[] {
  return [...new Set(seen.filter((url) => !isSameOriginRequest(url, ORIGIN)))];
}

for (const [label, path] of [
  ["home", "/"],
  ["text tool", "/tools/word-counter/"],
  ["image tool", "/tools/image-resize/"],
  ["PDF tool", "/tools/pdf-merge/"],
] as const) {
  test(`zero external network requests on ${label} (${path})`, async ({ page, context }) => {
    const requests = recordRequests(context, page);
    await page.goto(path, { waitUntil: "domcontentloaded" });
    await expect(page.locator("h1").first()).toBeVisible();
    await page.waitForTimeout(1800);
    const bad = external(requests.seen);
    expect(bad, `${label}: external requests ${bad.join(", ")}`).toEqual([]);
    expect(requests.seen.length, `${label}: expected same-origin asset requests`).toBeGreaterThan(0);
    requests.stop();
  });
}

test.describe("HTTP Client request generation", () => {
  // Measure the tool, not the offline worker’s install-time precache traffic.
  test.use({ serviceWorkers: "block" });

  for (const [scope, target] of [
    ["third-party", "https://example.invalid/api/toolkit-must-not-send"],
    ["same-origin", `${ORIGIN}/api/toolkit-must-not-send`],
  ] as const) {
    test(`HTTP Client generates code without sending a ${scope} request`, async ({ page, context }) => {
      const requests = recordRequests(context, page);
      await page.goto("/tools/http-client/", { waitUntil: "domcontentloaded" });
      await expect(page.locator("h1")).toContainText("HTTP Client");

      // Populate the actual Request URL option, not the generic text editor.
      await page.getByPlaceholder("https://example.com", { exact: true }).fill(target);
      await page.locator('[data-qa="tool-input"]').first().fill(target);
      await page.locator('[data-qa="tool-run"]').first().click();
      const output = page.locator('[data-qa="tool-output"]');
      await expect(output).toContainText(target);
      await expect(output).toContainText("fetch(");

      const bad = external(requests.seen);
      expect(bad, `external requests: ${bad.join(", ")}`).toEqual([]);
      expect(requests.seen.filter((url) => url.includes("/api/")), "no same-origin API calls").toEqual([]);
      requests.stop();
    });
  }
});

test("no third-party origins appear in the built HTML shell", async ({ page }) => {
  const requests = recordRequests(contextOf(page), page);
  await page.goto("/", { waitUntil: "networkidle" });
  const bad = external(requests.seen);
  expect(bad).toEqual([]);
  requests.stop();
});

function contextOf(page: Page): BrowserContext {
  return page.context();
}
