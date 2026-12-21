// Exercise the actual APK asset directory with the Android message protocol.
// This is a Chromium engine check. Device and Compose tests run separately.
import { chromium } from "playwright";
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { join } from "node:path";
import assert from "node:assert/strict";

const assets = fileURLToPath(new URL("../app/build/generated/toolkit/assets/", import.meta.url));
const fixtures = fileURLToPath(new URL("../../../tests/e2e/fixtures/", import.meta.url));
const { tools, labels } = JSON.parse(readFileSync(join(assets, "catalog.json")));
const { TOOLS } = await import("../../../src/core/registry.ts");
for (const tool of tools) {
  for (const field of tool.options ?? []) if (field.label.startsWith("tool.option.")) {
    assert.ok(labels[field.label] && labels[field.label] !== field.label, tool.id);
  }
}
assert.deepEqual(tools, JSON.parse(JSON.stringify(TOOLS)));
assert.equal(new Set(tools.map(t => t.id)).size, 546);
const site = "https://appassets.androidplatform.net";
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH, args: ["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"] });
const selected = new Set(process.argv.slice(2));
const results = [];
const errors = [];
const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
await page.addInitScript(() => Object.defineProperty(window, "localStorage", { value: null }));
page.on("pageerror", err => { errors.push(err.message); console.error("page", err.message); });
await page.route("**/*", route => {
  const url = new URL(route.request().url());
  if (url.origin !== site) return route.abort();
  const file = url.pathname.startsWith("/fixtures/") ? join(fixtures, url.pathname.slice(10)) : join(assets, "runtime", url.pathname);
  if (url.pathname === "/index.html") return route.fulfill({
    contentType: "text/html", body: readFileSync(file, "utf8").replaceAll("TOOLKIT_NONCE", crypto.randomUUID())
  });
  return route.fulfill({ path: file });
});
async function connect() {
  await page.goto(site + "/index.html");
  await page.evaluate(async () => {
    const { port1, port2 } = new MessageChannel();
    window.rpc = message => new Promise((resolve, reject) => {
      if (message.type === "directory" || message.type === "finish") { port1.postMessage(JSON.stringify(message)); resolve(); return; }
      const timer = setTimeout(() => reject(new Error("Timed out: " + message.type)), 45000);
      port1.onmessage = event => {
        const reply = JSON.parse(event.data);
        if (reply.type === "progress") return;
        clearTimeout(timer);
        if (reply.type === "error") reject(new Error(reply.message));
        else resolve(reply);
      };
      if (message.type === "chooseFolder") document.querySelector("button[data-folder-picker]").click();
      else if (message.type === "connect") window.postMessage("toolkit", location.origin, [port2]);
      else port1.postMessage(JSON.stringify(message));
    });
    await window.rpc({ type: "connect" });
  });
}
const rpc = msg => page.evaluate(data => window.rpc(data), msg);
import { sample } from "./samples.mjs";

try {
  await connect();
  for (const tool of tools) {
    const id = tool.id;
    if (selected.size && !selected.has(id)) continue;
    const item = { id };
    results.push(item);
    try {
      const request = sample(tool);
      if (id === "decrypt-text" || id === "decrypt-file") {
        const encrypt = tools.find(t=>t.id === id.replace("decrypt","encrypt"));
        await rpc({type:"open",id:encrypt.id});
        const encrypted = await rpc(sample(encrypt));
        if (id === "decrypt-text") request.text = encrypted.text;
        else {
          const info = await rpc({type:"export",index:0});
          const chunk = await rpc({type:"read",offset:0});
          assert.equal(Buffer.from(chunk.data,"base64").length,info.size);
          await rpc({type:"finish"});
          request.files = [{ name:info.name, mime:"application/octet-stream", path:"data:application/octet-stream;base64,"+chunk.data }];
        }
      }
      const ready = await rpc({type:"open", id});
      assert.equal(ready.id, id);
      item.editor = ready.editor;
      if (ready.editor) await page.locator(".custom-surface").waitFor({ state: "visible", timeout: 4000 });
      if (id === "zip-create") {
        assert.equal((await rpc({type:"chooseFolder"})).type, "directory");
        assert.ok(await page.locator("button[data-folder-picker]").isDisabled());
        request.files[0].relative = "nested/sample.png";
        await rpc({type:"directory", files:request.files});
        await page.getByText("nested/sample.png", {exact:true}).first().waitFor({timeout:8000});
        assert.ok(await page.locator("button[data-folder-picker]").isEnabled());
      }
      if (id === "photo-editor") {
        await page.locator('input[type="file"]').first().setInputFiles(join(fixtures, "sample.png"), { timeout: 8000 });
        await page.getByText("No photo loaded").waitFor({ state: "hidden", timeout: 8000 });
        // Thumbnail generation and IndexedDB creation run after the UI update.
        await page.waitForTimeout(1500);
        const count = await page.evaluate(async () => {
          if (!(await indexedDB.databases()).some(db => db.name === "everything-local")) return 0;
          return new Promise((resolve, reject) => {
            const request = indexedDB.open("everything-local");
            request.onerror = () => reject(request.error);
            request.onsuccess = () => {
              const db = request.result;
              const files = db.transaction("files").objectStore("files").count();
              files.onsuccess = () => resolve(files.result);
              files.onerror = () => reject(files.error);
              db.close();
            };
          });
        });
        assert.equal(count, 0, "Android should not retain file history");
      }
      if (id === "javascript-playground") {
        await page.getByRole("button", { name: "Sample", exact: true }).first().click({ timeout: 8000 });
        await page.getByRole("button", { name: "Run", exact: true }).first().click({ timeout: 8000 });
        await page.locator(".dsh-feature-playground li").filter({ hasText: "Loaded 3 tools" }).first().waitFor({ timeout: 8000 });
      }
      if (["screen","camera","microphone"].includes(tool.input)) {
        item.syntheticCapture = true;
        request.options = { seconds: 3, countdown: 0, width: 320, height: 240 };
        if (id === "webcam-photo") {
          const frame = await page.evaluate(async () => {
            const stream = await navigator.mediaDevices.getUserMedia({video:true});
            const video = document.createElement("video");
            video.srcObject = stream;
            await video.play();
            const canvas = document.createElement("canvas");
            canvas.width = video.videoWidth;
            canvas.height = video.videoHeight;
            canvas.getContext("2d").drawImage(video,0,0);
            stream.getTracks().forEach(t => t.stop());
            return canvas.toDataURL();
          });
          request.files = [{name:"photo.png",mime:"image/png",path:frame}];
        }
      }
      const result = await rpc(request);
      if (id === "decrypt-text") assert.equal(result.text, sample(tools.find(t=>t.id==="encrypt-text")).text);
      assert.equal(result.type,"result");
      if (id === "pdf-images") assert.ok(result.exports.length, "No PDF image export");
      if (id === "hex-decoder") assert.equal(result.text, "Hello");
      if (id === "url-decoder") assert.equal(result.text, "hello world");
      if (id === "base64-decode") assert.equal(result.text, "Hello");
      assert.ok(result.text || result.exports.length || Object.keys(result.metadata ?? {}).length || result.preview || result.notice,"empty result");
      item.output = result.text?.length;
      if (result.exports.length) {
        const info = await rpc({type:"export",index:0});
        assert.equal(info.type,"save");
        assert.ok(info.size > 0, "Empty export");
        for (let offset = 0; offset < info.size; offset += 49152) {
          const chunk = await rpc({type:"read",offset});
          assert.equal(chunk.offset,offset);
          const bytes = Buffer.from(chunk.data,"base64");
          assert.equal(bytes.length,Math.min(info.size - offset,49152));
          if (id === "zip-create" && offset === 0) assert.ok(bytes.includes("nested/sample.png"));
          if (offset === 0 && info.mime === "application/pdf") assert.equal(bytes.subarray(0,5).toString(),"%PDF-");
          if (offset === 0 && info.mime === "image/png") assert.equal(bytes.readUInt32BE(),0x89504e47);
        }
        await rpc({type:"finish"});
        item.bytes = info.size;
      }
      item.passed = true;
    } catch (error) {
      item.error = error.message.split("\n")[0];
      console.error(id, item.error);
      if (/Timed out|expired|previous file/.test(item.error)) await connect();
    }
    if (results.length % 50 === 0) console.log(results.length, "checked");
  }
} finally {
  await browser.close();
  writeFileSync(join(assets,"../../runtime-results.json"), JSON.stringify({ results, errors },null,2));
}
console.log(results.length, "tools,", results.filter(r=>r.passed).length,"sample runs passed,",results.filter(r=>r.syntheticCapture).length,"synthetic captures");
if (errors.length || results.some(r=>r.error)) process.exitCode = 1;
