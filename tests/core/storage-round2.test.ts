// @vitest-environment jsdom

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const STORES = ["kv", "favorites", "recents", "projects", "files", "pdfSessions", "pdfBlobs"];
type FakeData = Map<string, Map<string, unknown>>;
type FailRule = (store: string, op: string) => boolean;

// Minimal IndexedDB double. Each transaction applies on a copy and commits only when every request succeeds.
function createFakeIndexedDB(data: FakeData, fail: FailRule = () => false) {
  for (const store of STORES) if (!data.has(store)) data.set(store, new Map());

  const makeTransaction = (storeName: string, mode: "readonly" | "readwrite") => {
    const staged = new Map(data.get(storeName));
    const queued: Array<() => void> = [];
    let failed = false;
    const enqueue = (op: string, run: () => unknown) => {
      const request: { result?: unknown; error?: unknown; onsuccess?: () => void; onerror?: () => void } = {};
      queued.push(() => {
        if (failed) return;
        if (fail(storeName, op)) {
          failed = true;
          request.error = new Error(`injected ${op} failure on ${storeName}`);
          request.onerror?.();
          return;
        }
        request.result = run();
        request.onsuccess?.();
      });
      return request;
    };
    const objectStore = {
      get: (key: string) => enqueue("get", () => (staged.has(key) ? { key, value: staged.get(key) } : undefined)),
      getAll: () => enqueue("getAll", () => [...staged].map(([key, value]) => ({ key, value }))),
      put: (record: { key: string; value: unknown }) => enqueue("put", () => { staged.set(record.key, record.value); }),
      delete: (key: string) => enqueue("delete", () => { staged.delete(key); }),
      clear: () => enqueue("clear", () => { staged.clear(); }),
    };
    const tx = {
      oncomplete: null as null | (() => void),
      onerror: null as null | (() => void),
      onabort: null as null | (() => void),
      objectStore: () => objectStore,
    };
    setTimeout(() => {
      for (const step of queued) step();
      if (failed) {
        tx.onerror?.();
        tx.onabort?.();
        return;
      }
      if (mode === "readwrite") data.set(storeName, staged);
      tx.oncomplete?.();
    }, 0);
    return tx;
  };

  return {
    open: () => {
      const request: {
        result?: unknown;
        onupgradeneeded?: () => void;
        onsuccess?: () => void;
        onerror?: () => void;
        onblocked?: () => void;
      } = {};
      request.result = {
        objectStoreNames: { contains: (store: string) => data.has(store) },
        createObjectStore: (store: string) => { if (!data.has(store)) data.set(store, new Map()); },
        transaction: (storeName: string, mode: "readonly" | "readwrite") => makeTransaction(storeName, mode),
        close: () => undefined,
      };
      setTimeout(() => {
        request.onupgradeneeded?.();
        request.onsuccess?.();
      }, 0);
      return request;
    },
  };
}

async function loadWithDb(data: FakeData, fail?: FailRule) {
  vi.resetModules();
  vi.stubGlobal("indexedDB", createFakeIndexedDB(data, fail));
  return import("../../src/core/storage");
}

// An IndexedDB whose open fails (onerror) or is blocked (onblocked). Each open fires one event.
function brokenIndexedDB(event: "error" | "blocked") {
  return {
    open: () => {
      const request: { onerror?: () => void; onblocked?: () => void; onsuccess?: () => void } = {};
      setTimeout(() => (event === "error" ? request.onerror?.() : request.onblocked?.()), 0);
      return request;
    },
  };
}

const RECORD = {
  id: "file-unit-1",
  name: "notes.txt",
  size: 5,
  type: "text/plain",
  kind: "text",
  format: "txt",
  toolId: "word-counter",
  openedAt: 1700000000000,
};

function emptyData(): FakeData {
  return new Map(STORES.map((store) => [store, new Map<string, unknown>()]));
}

describe("D-INT-6: a failed or blocked open is a failure, not a missing store", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  for (const event of ["error", "blocked"] as const) {
    it(`returns false from every clear and erase when indexedDB.open fires ${event}`, async () => {
      vi.resetModules();
      vi.stubGlobal("indexedDB", brokenIndexedDB(event));
      const storage = await import("../../src/core/storage");
      expect(await storage.clearRecentTools()).toBe(false);
      expect(await storage.clearRecentFiles()).toBe(false);
      expect(await storage.removeRecentFile("file-unit-1")).toBe(false);
      expect(await storage.eraseAllLocalData()).toBe(false);
    });
  }

  it("returns true from every clear and erase when indexedDB is undefined", async () => {
    vi.resetModules();
    vi.stubGlobal("indexedDB", undefined);
    const storage = await import("../../src/core/storage");
    expect(await storage.clearRecentTools()).toBe(true);
    expect(await storage.clearRecentFiles()).toBe(true);
    expect(await storage.removeRecentFile("file-unit-1")).toBe(true);
    expect(await storage.eraseAllLocalData()).toBe(true);
  });
});

describe("D-INT-7: erase removes invoice drafts from localStorage", () => {
  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    localStorage.clear();
  });

  it("removes lk:doc:* keys and keeps other keys", async () => {
    vi.resetModules();
    vi.stubGlobal("indexedDB", undefined);
    localStorage.setItem("lk:doc:test", JSON.stringify({ lines: [] }));
    localStorage.setItem("toolkit:doc:test", JSON.stringify({ lines: [] }));
    localStorage.setItem("lk:other", "keep");
    const storage = await import("../../src/core/storage");
    expect(await storage.eraseAllLocalData()).toBe(true);
    expect(localStorage.getItem("lk:doc:test")).toBeNull();
    expect(localStorage.getItem("toolkit:doc:test")).toBeNull();
    expect(localStorage.getItem("lk:other")).toBe("keep");
  });

  it("returns false when a draft removal throws", async () => {
    vi.resetModules();
    vi.stubGlobal("indexedDB", undefined);
    localStorage.setItem("lk:doc:test", "{}");
    vi.spyOn(Storage.prototype, "removeItem").mockImplementation(() => { throw new Error("denied"); });
    const storage = await import("../../src/core/storage");
    expect(await storage.eraseAllLocalData()).toBe(false);
  });
});

describe("D-INT-12: migration strips the body under the stored key", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  it("a body stored under a key that differs from its id loses its blob and keeps its row", async () => {
    const data = emptyData();
    data.get("files")!.set("row-key", { ...RECORD, id: "other-id", blob: new Blob(["hello"]) });
    const storage = await loadWithDb(data);
    await storage.migrateFileBodies();
    const row = data.get("files")!.get("row-key") as Record<string, unknown>;
    expect(row).toBeDefined();
    expect(row).not.toHaveProperty("blob");
    expect(row.id).toBe("other-id");
    expect(data.get("files")!.has("other-id")).toBe(false);
  });
});

describe("D-INT-13: migration does not recreate a row deleted after its read", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  it("a row deleted between the read and the strip is not written back", async () => {
    const data = emptyData();
    data.get("files")!.set(RECORD.id, { ...RECORD, blob: new Blob(["hello"]) });
    let deleted = false;
    const storage = await loadWithDb(data, (store, op) => {
      // Runs when the files read executes. Another tab deletes the row after the read snapshot.
      if (store === "files" && op === "getAll" && !deleted) {
        deleted = true;
        data.get("files")!.delete(RECORD.id);
      }
      return false;
    });
    await storage.migrateFileBodies();
    expect(data.get("files")!.has(RECORD.id)).toBe(false);
  });
});

describe("D-INT-11: a failed final list write does not fail clearRecentFiles", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  it("returns true when every row delete succeeds and only the list write fails", async () => {
    const data = emptyData();
    for (const id of ["rec-a", "rec-b"]) data.get("files")!.set(id, { ...RECORD, id });
    data.get("recents")!.set("files", ["rec-a", "rec-b"]);
    const storage = await loadWithDb(data, (store, op) => store === "recents" && op === "put");
    expect(await storage.clearRecentFiles()).toBe(true);
    expect(data.get("files")!.size).toBe(0);
  });
});

describe("D-INT-15: a failed row write does not add the row to the list", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  it("returns null and leaves the recents list unchanged when the row put fails", async () => {
    const data = emptyData();
    data.get("kv")!.set("preferences", { theme: "light", exportFormats: {}, locale: "en", rememberFiles: true });
    data.get("files")!.set("rec-a", { ...RECORD, id: "rec-a" });
    data.get("recents")!.set("files", ["rec-a"]);
    const storage = await loadWithDb(data, (store, op) => store === "files" && op === "put");
    const result = await storage.addRecentFile(new File(["hello"], "new.txt", { type: "text/plain" }), "word-counter");
    expect(result).toBeNull();
    expect(data.get("recents")!.get("files")).toEqual(["rec-a"]);
    expect([...data.get("files")!.keys()]).toEqual(["rec-a"]);
  });

  it("without IndexedDB, returns the record and lists it", async () => {
    vi.resetModules();
    vi.stubGlobal("indexedDB", undefined);
    const storage = await import("../../src/core/storage");
    const record = await storage.addRecentFile(new File(["hello"], "mem.txt", { type: "text/plain" }), "word-counter");
    expect(record).not.toBeNull();
    expect((record as { name: string }).name).toBe("mem.txt");
    const listed = await storage.getRecentFiles();
    expect(listed.map((row) => row.name)).toEqual(["mem.txt"]);
  });
});

describe("R1: a failed IndexedDB read falls back to the session mirror", () => {
  afterEach(() => { vi.unstubAllGlobals(); });

  it("a failed get returns the value written earlier in this session", async () => {
    let failing = false;
    const data = emptyData();
    const storage = await loadWithDb(data, (store, op) => failing && store === "kv" && op === "get");
    await storage.writeLocal("kv", "preferences", { sidebarCollapsed: true });
    failing = true;
    expect(await storage.readLocal("kv", "preferences", {})).toEqual({ sidebarCollapsed: true });
  });

  it("a missing row returns the fallback, even when the mirror holds a value", async () => {
    const data = emptyData();
    const storage = await loadWithDb(data);
    await storage.writeLocal("kv", "k-missing", "mirror-value");
    data.get("kv")!.delete("k-missing");
    expect(await storage.readLocal("kv", "k-missing", "fallback")).toBe("fallback");
  });

  it("a failed getAll returns the values written earlier in this session", async () => {
    let failing = false;
    const data = emptyData();
    const storage = await loadWithDb(data, (store, op) => failing && store === "files" && op === "getAll");
    await storage.writeLocal("files", "f1", { id: "f1" });
    failing = true;
    expect(await storage.readAllLocal("files")).toEqual([{ id: "f1" }]);
  });

  it("a successful empty getAll returns [] even when the mirror holds values", async () => {
    const data = emptyData();
    const storage = await loadWithDb(data);
    await storage.writeLocal("files", "f1", { id: "f1" });
    data.get("files")!.clear();
    expect(await storage.readAllLocal("files")).toEqual([]);
  });

  it("a preference set earlier in the session survives a failed read", async () => {
    let failing = false;
    const data = emptyData();
    const storage = await loadWithDb(data, (store, op) => failing && store === "kv" && op === "get");
    await storage.setPreferences({ sidebarCollapsed: true });
    failing = true;
    await storage.setPreferences({ theme: "dark" });
    const prefs = await storage.getPreferences();
    expect(prefs.sidebarCollapsed).toBe(true);
    expect(prefs.theme).toBe("dark");
  });
});
