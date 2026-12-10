import assert from "node:assert/strict";
import { mkdtemp, mkdir, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { checkAssets, checkConfig } from "./check-static-deploy.mjs";

function config(extra = {}, assets = {}) {
  return JSON.stringify({
    name: "toolkit",
    compatibility_date: "2026-12-04",
    routes: [{ pattern: "toolkit.love", custom_domain: true }],
    assets: { directory: "./dist", not_found_handling: "404-page", ...assets },
    ...extra,
  });
}

async function fixture(t) {
  const directory = await mkdtemp(join(tmpdir(), "toolkit-static-test-"));
  t.after(() => rm(directory, { recursive: true, force: true }));
  for (const file of ["index.html", "404.html", "sw.js"]) await writeFile(join(directory, file), "shell");
  return directory;
}

test("allows pure static Workers assets and explicitly asset-first routing", () => {
  assert.doesNotThrow(() => checkConfig(config()));
  assert.doesNotThrow(() => checkConfig(config({}, { run_worker_first: false })));
});

test("rejects Worker entrypoints, metered bindings, environment overrides and invalid syntax", () => {
  for (const key of ["main", "kv_namespaces", "r2_buckets", "d1_databases", "ai", "env", "triggers"]) {
    assert.throws(() => checkConfig(config({ [key]: {} })), new RegExp(`wrangler\\.${key}`));
  }
  assert.throws(() => checkConfig(config({}, { run_worker_first: true })), /run_worker_first/);
  assert.throws(() => checkConfig(config({}, { run_worker_first: ["/api/*"] })), /run_worker_first/);
  assert.throws(() => checkConfig(config({ routes: [{ pattern: "toolkit.love/api/*", custom_domain: true }] })), /plain hostnames/);
  assert.throws(() => checkConfig(config() + "// comment"), /strict JSON/);
});

test("counts nested files with inclusive Free plan boundaries", async (t) => {
  const directory = await fixture(t);
  await mkdir(join(directory, "assets"));
  await writeFile(join(directory, "assets", "pdf.worker.mjs"), "abcde");
  assert.deepEqual(await checkAssets(directory, { fileLimit: 4, byteLimit: 5 }), { count: 4, largest: 5 });
  await assert.rejects(checkAssets(directory, { fileLimit: 3, byteLimit: 5 }), /4 files, over the 3-file/);
  await writeFile(join(directory, "assets", "too-big.js"), "abcdef");
  await assert.rejects(checkAssets(directory, { fileLimit: 20, byteLimit: 5 }), /assets\/too-big\.js is 6 bytes/);
});

test("rejects accidental server-function entrypoints and symlinks, not browser worker assets", async (t) => {
  const directory = await fixture(t);
  await writeFile(join(directory, "_worker.js"), "worker");
  await assert.rejects(checkAssets(directory), /server-function artifact: dist\/_worker\.js/);
  await rm(join(directory, "_worker.js"));
  await mkdir(join(directory, "functions"));
  await assert.rejects(checkAssets(directory), /server-function artifact: dist\/functions/);
  await rm(join(directory, "functions"), { recursive: true });
  await symlink(join(directory, "index.html"), join(directory, "link.html"));
  await assert.rejects(checkAssets(directory), /not a regular file/);
});
