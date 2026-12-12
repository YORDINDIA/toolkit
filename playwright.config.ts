import { defineConfig } from "@playwright/test";

const BASE_URL = "http://127.0.0.1:4173";

export default defineConfig({
  testDir: "./tests/e2e",
  testMatch: "**/*.spec.ts",
  outputDir: "./tests/e2e/.results",
  fullyParallel: true,
  workers: 4,
  retries: 0,
  reporter: [
    ["list"],
    ["json", { outputFile: "./tests/e2e/.results/results.json" }],
  ],
  timeout: 60000,
  expect: { timeout: 10000 },
  use: {
    baseURL: BASE_URL,
    channel: "chrome",
    headless: true,
    viewport: { width: 1440, height: 900 },
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
    permissions: [],
  },
  webServer: {
    // Vite can leave a lock record after an interrupted preview process. The
    // explicit bypass lets Playwright recover while strictPort still prevents
    // accidentally attaching to a different server.
    command: "npm run preview -- --host 127.0.0.1 --port 4173 --strictPort --bypass-lock",
    url: BASE_URL,
    reuseExistingServer: true,
    timeout: 120000,
    stdout: "ignore",
    stderr: "pipe",
  },
});
