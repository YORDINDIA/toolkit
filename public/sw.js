/* global self, caches, fetch, Request, Response */
// Offline shell. scripts/generate-routes.mjs injects the build manifest as:
//   self.__PRECACHE__ = ["./", "./index.html", "/assets/index-Ab12Cd34.js", ...];
// Every cache write runs inside event.waitUntil.

const SHELL = ["./", "./index.html"];
const PRECACHE = Array.isArray(self.__PRECACHE__) && self.__PRECACHE__.length
  ? self.__PRECACHE__.map(String)
  : SHELL;

function hash(value) {
  let result = 0x811c9dc5;
  for (let index = 0; index < value.length; index += 1) {
    result ^= value.charCodeAt(index);
    result = Math.imul(result, 0x01000193);
  }
  return (result >>> 0).toString(36);
}

const CACHE = `toolkit-v${hash(PRECACHE.join("|"))}`;
const ICON_CACHE = "toolkit-icons-v2";

function sameOrigin(url) {
  try {
    return new URL(url, self.location.href).origin === self.location.origin;
  } catch {
    return false;
  }
}

function isHashedAsset(pathname) {
  return /(?:^|\/)assets\//.test(pathname) ||
    /\.[a-z0-9_-]{6,}\.(js|mjs|css|woff2?|ttf|otf|png|jpe?g|gif|svg|webp|avif|ico|json)$/i.test(pathname);
}

function offlineResponse(request) {
  if (request.mode === "navigate") {
    return new Response(
      "<!doctype html><meta charset=\"utf-8\"><title>Offline</title><p>Offline. Reconnect once to cache the app.</p>",
      { status: 503, headers: { "Content-Type": "text/html; charset=utf-8" } },
    );
  }
  return new Response("", { status: 503, statusText: "Offline" });
}

// Storage is an optimization: quota, private-mode or cache-read failures
// must never turn a usable online response into a synthetic 503.
async function matchCached(name, request, options) {
  try {
    return await (await caches.open(name)).match(request, options);
  } catch {
    return undefined;
  }
}

function fetchAndCache(event, name) {
  const request = event.request;
  const network = fetch(request).catch(() => undefined);
  // Register lifetime work during dispatch. Clone before the response is
  // handed to the browser; do not block delivery on a slow disk write.
  event.waitUntil(network.then(async (response) => {
    if (!response || !response.ok || response.type !== "basic") return;
    try {
      const copy = response.clone();
      await (await caches.open(name)).put(request, copy);
    } catch {
      // Browsing still works without writable cache storage.
    }
  }));
  return network;
}

function networkFirst(event) {
  const network = fetchAndCache(event, CACHE);
  return network.then(async (response) => response ||
    await matchCached(CACHE, event.request) || offlineResponse(event.request));
}

function staleWhileRevalidate(event, name = CACHE) {
  const network = fetchAndCache(event, name);
  return matchCached(name, event.request).then(async (cached) => cached ||
    await network || offlineResponse(event.request));
}

function navigation(event) {
  const network = fetchAndCache(event, CACHE);
  return network.then(async (response) => response ||
    await matchCached(CACHE, event.request, { ignoreSearch: true }) ||
    await matchCached(CACHE, new URL("index.html", self.registration.scope)) ||
    offlineResponse(event.request));
}

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    // Keep installation memory and connection bursts bounded even for thousands
    // of prerendered pages. A missing optional entry must not halt other workers.
    const urls = PRECACHE.filter(sameOrigin);
    let index = 0;
    const worker = async () => {
      while (index < urls.length) {
        const url = urls[index++];
        try { await cache.add(new Request(url, { cache: "reload" })); } catch { /* best effort */ }
      }
    };
    await Promise.all(Array.from({ length: Math.min(12, urls.length) }, worker));
    await self.skipWaiting();
  })());
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(
      keys
        .filter((key) => {
          // Main caches: purge old precaches (`local-kit-*` / `toolkit-v*`
          // and any other non-icon `toolkit-*`), exempting the current CACHE.
          // Icon caches are handled by their own rule below: the main rule
          // excludes the `toolkit-icons-` prefix so it can neither delete the
          // current icon cache nor keep stale ones, and vice versa.
          if (key.startsWith("toolkit-icons-")) return key !== ICON_CACHE;
          return (key.startsWith("local-kit-") || key.startsWith("toolkit-")) && key !== CACHE;
        })
        .map((key) => caches.delete(key)),
    );
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", (event) => {
  const request = event.request;
  if (request.method !== "GET") return;
  if (request.headers.has("range")) return;
  let url;
  try {
    url = new URL(request.url);
  } catch {
    return;
  }
  if (url.origin !== self.location.origin) return;
  if (url.protocol !== "http:" && url.protocol !== "https:") return;

  if (request.mode === "navigate") {
    event.respondWith(navigation(event));
  } else if (url.pathname.includes("/icons/")) {
    event.respondWith(staleWhileRevalidate(event, ICON_CACHE));
  } else if (isHashedAsset(url.pathname)) {
    event.respondWith(staleWhileRevalidate(event));
  } else {
    event.respondWith(networkFirst(event));
  }
});
