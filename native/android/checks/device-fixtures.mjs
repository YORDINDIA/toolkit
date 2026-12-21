// Test APK only. Embed small fixture files so the WebView tests need no storage permission.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { TOOLS } from "../../../src/core/registry.ts";
import { sample } from "./samples.mjs";
const out = new URL("../app/build/generated/device-fixtures/", import.meta.url);
mkdirSync(out, { recursive: true });
const cases = {};
for (const tool of TOOLS) {
  const request = sample(tool);
  for (const file of request.files ?? []) {
    const path = new URL("../../../tests/e2e" + file.path, import.meta.url);
    file.path = "data:" + file.mime + ";base64," + readFileSync(path).toString("base64");
  }
  cases[tool.id] = request;
}
writeFileSync(new URL("cases.json", out), JSON.stringify(cases));
