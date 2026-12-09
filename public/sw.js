/* global self, caches, fetch, Request, Response */
// Offline shell. scripts/generate-routes.mjs injects the build manifest as:
//   self.__PRECACHE__ = ["./", "./index.html", "/assets/index-Ab12Cd34.js", ...];
// Every cache write runs inside event.waitUntil.

const SHELL = ["./", "./index.html"];
const PRECACHE = Array.isArray(self.__PRECACHE__) && self.__PRECACHE__.length
  ? self.__PRECACHE__.map(String)
  : SHELL;
const NAV_FALLBACK = "./index.html";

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

async function cacheResponse(request, response) {
  if (!response || !response.ok || response.type !== "basic") return;
  const cache = await caches.open(CACHE);
  await cache.put(request, response.clone());
}

function networkFirst(event) {
  const request = event.request;
  const update = fetch(request)
    .then(async (response) => {
      await cacheResponse(request, response);
      return response;
    })
    .catch(() => undefined);
  event.waitUntil(update);
  return update.then((response) => {
    if (response) return response;
    return caches.match(request).then((cached) => cached || offlineResponse(request));
  });
}

function staleWhileRevalidate(event) {
  const request = event.request;
  const update = fetch(request)
    .then(async (response) => {
      await cacheResponse(request, response);
      return response;
    })
    .catch(() => undefined);
  event.waitUntil(update);
  return caches.match(request).then((cached) => cached || update.then((response) => response || offlineResponse(request)));
}

async function staleWhileRevalidateIcon(event) {
  const request = event.request;
  let cache;
  let cached;
  try {
    cache = await caches.open(ICON_CACHE);
    cached = await cache.match(request);
  } catch {
    cache = undefined;
    cached = undefined;
  }
  const update = (async () => {
    try {
      const response = await fetch(request);
      if (response && response.ok && response.type === "basic" && cache) {
        try {
          await cache.put(request, response.clone());
        } catch {
          // A cache-put failure must never discard the network response.
        }
      }
      return response;
    } catch {
      return undefined;
    }
  })();
  event.waitUntil(update);
  if (cached) return cached;
  const response = await update;
  return response || offlineResponse(request);
}

function navigation(event) {
  const request = event.request;
  const update = fetch(request)
    .then(async (response) => {
      if (response && response.ok && response.type === "basic") {
        const cache = await caches.open(CACHE);
        await cache.put(request, response.clone());
      }
      return response;
    })
    .catch(() => undefined);
  event.waitUntil(update);
  return update.then((response) => {
    if (response) return response;
    return caches.match(request, { ignoreSearch: true })
      .then((cached) => cached || caches.match(new URL("index.html", self.registration.scope)))
      .then((cached) => cached || caches.match(NAV_FALLBACK))
      .then((cached) => cached || offlineResponse(request));
  });
}

self.addEventListener("install", (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await Promise.allSettled(
      PRECACHE.filter(sameOrigin).map((url) => cache.add(new Request(url, { cache: "reload" }))),
    );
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
    event.respondWith(staleWhileRevalidateIcon(event).catch(() => offlineResponse(request)));
  } else if (isHashedAsset(url.pathname)) {
    event.respondWith(staleWhileRevalidate(event));
  } else {
    event.respondWith(networkFirst(event));
  }
});
