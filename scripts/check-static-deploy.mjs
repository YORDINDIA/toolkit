import { readFile, readdir, stat } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// Cloudflare Workers Free static asset limits:
// https://developers.cloudflare.com/workers/platform/limits/#static-assets
export const FREE_ASSET_FILES = 20_000;
export const FREE_ASSET_BYTES = 25 * 1024 * 1024;

function requireKeys(value, allowed, label) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error(`${label} must be an object.`);
  }
  for (const key of Object.keys(value)) {
    if (!allowed.includes(key)) {
      throw new Error(`${label}.${key} is not allowed in Toolkit's static-only deployment. Keep Worker code, bindings, and dynamic configuration out of this project.`);
    }
  }
}

export function checkConfig(source) {
  // Wrangler accepts JSONC, but this repository intentionally uses strict JSON.
  // This avoids silently stripping comments from strings or adding a parser dependency.
  let config;
  try {
    config = JSON.parse(source);
  } catch {
    throw new Error("Keep wrangler.jsonc as strict JSON (no comments or trailing commas) for the static-only deployment check.");
  }
  requireKeys(config, ["$schema", "name", "compatibility_date", "assets", "routes", "workers_dev", "preview_urls"], "wrangler");
  requireKeys(config.assets, ["directory", "not_found_handling", "html_handling", "run_worker_first"], "wrangler.assets");
  if (config.assets.directory !== "./dist") throw new Error("wrangler.assets.directory must be ./dist.");
  if (config.assets.not_found_handling !== "404-page") throw new Error("Keep wrangler.assets.not_found_handling set to 404-page.");
  if (Object.hasOwn(config.assets, "run_worker_first") && config.assets.run_worker_first !== false) {
    throw new Error("Omit wrangler.assets.run_worker_first or set it to false; do not invoke a Worker before static assets.");
  }
  if (!Array.isArray(config.routes)) throw new Error("wrangler.routes must be an array of static custom domains.");
  for (const [index, route] of config.routes.entries()) {
    requireKeys(route, ["pattern", "custom_domain"], `wrangler.routes[${index}]`);
    if (typeof route.pattern !== "string" || !/^[a-z0-9.-]+\.[a-z]{2,}$/i.test(route.pattern) || route.custom_domain !== true) {
      throw new Error("Use plain hostnames with custom_domain: true for Toolkit routes.");
    }
  }
}

export async function checkAssets(dist, { fileLimit = FREE_ASSET_FILES, byteLimit = FREE_ASSET_BYTES } = {}) {
  let count = 0;
  let largest = 0;
  async function walk(directory, prefix = "") {
    for (const file of await readdir(directory, { withFileTypes: true })) {
      const path = join(directory, file.name);
      const relative = prefix + file.name;
      if (file.name === "_worker.js" || (!prefix && file.name === "functions" && file.isDirectory())) {
        throw new Error(`Unexpected server-function artifact: dist/${relative}. Toolkit serves static files only.`);
      }
      if (file.isDirectory()) {
        await walk(path, relative + "/");
      } else if (file.isFile()) {
        const { size } = await stat(path);
        count += 1;
        largest = Math.max(size, largest);
        if (size > byteLimit) throw new Error(`dist/${relative} is ${size} bytes, over the ${byteLimit}-byte Free plan per-asset limit.`);
      } else {
        throw new Error(`dist/${relative} is not a regular file or directory. Emit a real static file instead.`);
      }
    }
  }
  await walk(dist);
  if (count > fileLimit) throw new Error(`dist contains ${count} files, over the ${fileLimit}-file Free plan limit.`);
  for (const required of ["index.html", "404.html", "sw.js"]) {
    const info = await stat(join(dist, required)).catch(() => null);
    if (!info?.isFile() || info.size === 0) throw new Error(`Missing or empty dist/${required}. Run npm run build first.`);
  }
  return { count, largest };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const root = fileURLToPath(new URL("../", import.meta.url));
    checkConfig(await readFile(join(root, "wrangler.jsonc"), "utf8"));
    const { count, largest } = await checkAssets(join(root, "dist"));
    console.log(`Static-only deployment: ${count}/${FREE_ASSET_FILES} files; largest ${largest}/${FREE_ASSET_BYTES} bytes.`);
  } catch (error) {
    console.error(`Static deployment check failed: ${error.message}`);
    process.exitCode = 1;
  }
}
