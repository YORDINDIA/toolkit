// @vitest-environment node
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { describe, expect, it } from "vitest";

const source = readFileSync("public/sw.js", "utf8");
const site = "https://toolkit.example";
const routes = ["/tools/json-studio/", "/assets/main.js", "/icons/sample.webp", "/sample.json"];

async function dispatch(path: string, storage: "quota" | "denied" | "miss", online: boolean) {
  const callbacks = new Map<string, (event: object) => void>();
  const self = {
    location: new URL(site), registration: { scope: site + "/" },
    addEventListener: (name: string, callback: (event: object) => void) => callbacks.set(name, callback),
  };
  const live = new Response("live");
  Object.defineProperty(live, "type", { value: "basic" });
  const cache = {
    match: async () => undefined,
    put: async () => { if (storage === "quota") throw new Error("QuotaExceededError"); },
  };
  const caches = { open: async () => { if (storage === "denied") throw new Error("SecurityError"); return cache; } };
  runInNewContext(source, { self, caches, URL, Response, fetch: async () => {
    if (!online) throw new TypeError("Offline");
    return live;
  } });
  let inDispatch = true;
  const pending: Promise<unknown>[] = [];
  let result: Promise<Response> | undefined;
  callbacks.get("fetch")!({
    request: { url: site + path, method: "GET", headers: new Headers(), mode: path.endsWith("/") ? "navigate" : "cors" },
    respondWith: (response: Promise<Response>) => { result = response; },
    waitUntil: (work: Promise<unknown>) => { expect(inDispatch).toBe(true); pending.push(work); },
  });
  inDispatch = false;
  expect(result).toBeDefined();
  const response = await result!;
  await Promise.all(pending);
  return response;
}

describe("service worker delivers responses independently of CacheStorage", () => {
  for (const route of routes) {
    for (const storage of ["quota", "denied"] as const) {
      it(`preserves the network response for ${route} with ${storage} storage`, async () => {
        const response = await dispatch(route, storage, true);
        expect(response.status).toBe(200);
        expect(await response.text()).toBe("live");
      });
    }
    it(`returns an offline response for uncached ${route}`, async () => {
      expect((await dispatch(route, "miss", false)).status).toBe(503);
    });
  }
});
