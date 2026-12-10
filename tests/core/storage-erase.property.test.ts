// @vitest-environment jsdom

import { afterEach, expect, it, vi } from "vitest";

const stores = ["kv", "favorites", "recents", "projects", "files", "pdfSessions", "pdfBlobs"] as const;
type Store = typeof stores[number];
type Entry = { key: string; value: unknown };
type Operation = "get" | "getAll" | "put" | "delete" | "clear";
type Attempt = { store: Store; operation: Operation; key?: string };
type Fault = (attempt: Attempt) => "request" | "commit" | undefined;
type Event = (() => void) | undefined;

function database(fault: Fault) {
  const data = Object.fromEntries(stores.map(store => [store, new Map<string, unknown>()])) as Record<Store, Map<string, unknown>>;
  const connection = {
    transaction(store: Store) {
      const draft = new Map(data[store]);
      const requests: Array<() => void> = [];
      let aborted = false;
      let commitFault = false;
      function request<T>(operation: Operation, run: () => T, key?: string) {
        const req = { result: undefined as T | undefined, onsuccess: undefined as Event, onerror: undefined as Event };
        requests.push(() => {
          const outcome = fault({ store, operation, key });
          if (outcome === "request") {
            aborted = true;
            req.onerror?.();
            return;
          }
          req.result = run();
          req.onsuccess?.();
          commitFault ||= outcome === "commit";
        });
        return req;
      }
      const tx = {
        oncomplete: undefined as Event,
        onerror: undefined as Event,
        onabort: undefined as Event,
        objectStore: () => ({
          get: (key: string) => request("get", () => draft.has(key) ? { key, value: draft.get(key) } : undefined, key),
          getAll: () => request("getAll", () => [...draft].map(([key, value]) => ({ key, value }))),
          put: ({ key, value }: Entry) => request("put", () => draft.set(key, value), key),
          delete: (key: string) => request("delete", () => draft.delete(key), key),
          clear: () => request("clear", () => draft.clear()),
        }),
      };
      queueMicrotask(() => {
        // Work enqueued by an onsuccess handler joins this same transaction.
        for (const run of requests) {
          if (aborted) break;
          run();
        }
        if (aborted) {
          tx.onerror?.();
          tx.onabort?.();
        } else if (commitFault) tx.onabort?.();
        else {
          data[store] = draft;
          tx.oncomplete?.();
        }
      });
      return tx;
    },
  };
  return {
    data,
    indexedDB: {
      open() {
        const req = { result: connection, onsuccess: undefined as Event };
        queueMicrotask(() => req.onsuccess?.());
        return req;
      },
    },
  };
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  localStorage.clear();
});

const drafts = ["toolkit:doc:synthetic", "lk:doc:synthetic"] as const;
const unrelated = ["toolkit:doc", "lk:other", "unrelated"] as const;
const partitions = [...stores, ...drafts] as const;
type Partition = typeof partitions[number];

// A quiescent erase is set projection: keep a partition iff its transaction/removal aborted.
// The unrelated partitions are not part of the erase domain and stay byte-for-byte.
function eraseModel(failures: ReadonlySet<Partition>) {
  return { survives: new Set(partitions.filter(partition => failures.has(partition))), success: failures.size === 0 };
}

it("agrees with the independent erase model for every failure partition and retries to empty", async () => {
  let faults = new Set<Partition>();
  let phase: "request" | "commit" = "request";
  const fake = database(({ store, operation }) => operation === "clear" && faults.has(store) ? phase : undefined);
  vi.resetModules();
  vi.stubGlobal("indexedDB", fake.indexedDB);
  const storage = await import("../../src/core/storage");
  const remove = Storage.prototype.removeItem;
  vi.spyOn(Storage.prototype, "removeItem").mockImplementation(function (this: Storage, key: string) {
    if (drafts.some(draft => draft === key && faults.has(draft))) throw new Error("Synthetic removal failure");
    return remove.call(this, key);
  });

  for (const faultPhase of ["request", "commit"] as const) {
    phase = faultPhase;
    // All 2^9 subsets: seven IndexedDB partitions and two distinct invoice-draft prefixes.
    for (let mask = 0; mask < 2 ** partitions.length; mask++) {
      faults = new Set(partitions.filter((_, i) => mask & (1 << i)));
      for (const store of stores) {
        fake.data[store].set("synthetic", store);
        fake.data[store].set("second", "sentinel");
      }
      for (const key of [...drafts, ...unrelated]) localStorage.setItem(key, key);
      const current = () => new Set<Partition>([
        ...stores.filter(store => {
          const size = fake.data[store].size;
          if (size !== 0 && size !== 2) throw new Error("Synthetic transaction partially committed");
          return size > 0;
        }),
        ...drafts.filter(key => localStorage.getItem(key) !== null),
      ]);
      const model = eraseModel(faults);
      const label = `${phase} / fault mask ${mask}`;
      expect(await storage.eraseAllLocalData(), label).toBe(model.success);
      expect(current(), label).toEqual(model.survives);
      for (const key of unrelated) expect(localStorage.getItem(key), label).toBe(key);
      faults.clear();
      expect(await storage.eraseAllLocalData(), label).toBe(true);
      expect(current(), label).toEqual(new Set());
    }
  }
});

it("does not report a successful recent-file clear while fallback reads can recover a mirror-only row", async () => {
  let failPut = false;
  let failRead = false;
  const fake = database(({ store, operation }) => store === "files" &&
    ((operation === "put" && failPut) || (operation === "getAll" && failRead)) ? "request" : undefined);
  vi.resetModules();
  vi.stubGlobal("indexedDB", fake.indexedDB);
  const storage = await import("../../src/core/storage");
  await storage.setPreferences({ rememberFiles: true });
  failPut = true;
  const file = new File(["synthetic"], "synthetic.txt", { type: "text/plain" });
  expect(await storage.addRecentFile(file, "word-counter", { thumb: null })).toBeNull();
  expect(fake.data.files.size).toBe(0);
  failRead = true;
  expect((await storage.readAllLocal<{ name: string }>("files")).map(row => row.name)).toEqual(["synthetic.txt"]);
  failRead = false;
  expect(await storage.clearRecentFiles()).toBe(true);
  failRead = true;
  expect(await storage.readAllLocal("files")).toEqual([]);
});

it("clears divergent, durable-only and mirror-only copies without changing other stores", async () => {
  let failOperation: Operation | undefined;
  const fake = database(({ store, operation }) => store === "files" && operation === failOperation ? "commit" : undefined);
  vi.resetModules();
  vi.stubGlobal("indexedDB", fake.indexedDB);
  const storage = await import("../../src/core/storage");
  await storage.writeLocal("projects", "synthetic", "preserve");

  const copies = ["durable-only", "mirror-only", "same-key"] as const;
  for (const mode of [undefined, "getAll", "delete"] as const) {
    // Cross all independent presence masks with a successful run, read abort, and delete abort.
    for (let mask = 0; mask < 2 ** copies.length; mask++) {
      const data = fake.data.files;
      failOperation = undefined;
      const durableOnly = Boolean(mask & 1);
      const mirrorOnly = Boolean(mask & 2);
      const divergent = Boolean(mask & 4);
      if (durableOnly) data.set("durable", "durable value");
      if (divergent) {
        await storage.writeLocal("files", "same", "mirror version");
        fake.data.files.set("same", "durable version");
      }
      if (mirrorOnly) {
        failOperation = "put";
        expect(await storage.writeLocal("files", "mirror", "failed mirror write")).toBe(false);
      }
      const initial = new Map(fake.data.files);
      const expectedFailure = mode === "getAll" || (mode === "delete" && initial.size > 0);
      const label = `${mode ?? "success"} / presence mask ${mask}`;
      failOperation = mode;
      expect(await storage.clearRecentFiles(), label).toBe(!expectedFailure);
      expect(fake.data.files, label).toEqual(expectedFailure ? initial : new Map());
      failOperation = undefined;
      if (expectedFailure) expect(await storage.clearRecentFiles(), label).toBe(true);
      failOperation = "getAll";
      expect(await storage.readAllLocal("files"), label).toEqual([]);
      expect(await storage.readLocal("projects", "synthetic", "missing"), label).toBe("preserve");
    }
  }
});

it("continues to clear recent metadata when IndexedDB is absent", async () => {
  vi.resetModules();
  vi.stubGlobal("indexedDB", undefined);
  const storage = await import("../../src/core/storage");
  await storage.writeLocal("files", "not-listed", "mirror-only");
  await storage.writeLocal("files", "listed", "also mirrored");
  await storage.writeLocal("recents", "files", ["listed"]);
  await storage.writeLocal("kv", "unrelated", "preserve");
  expect(await storage.clearRecentFiles()).toBe(true);
  expect(await storage.readAllLocal("files")).toEqual([]);
  expect(await storage.readLocal("recents", "files", null)).toEqual([]);
  expect(await storage.readLocal("kv", "unrelated", null)).toBe("preserve");
});

function seedLegacyMigration(data: ReturnType<typeof database>["data"]) {
  const metadata = { id: "metadata-id", name: "synthetic.txt", toolId: "word-counter" };
  const listing = ["stored-key"];
  data.files.set("stored-key", { ...metadata, blob: new Blob(["synthetic legacy bytes"]) });
  data.files.set("no-body", { name: "preserve clean metadata" });
  data.pdfBlobs.set("legacy-pdf", new Blob(["synthetic PDF body"]));
  data.recents.set("files", listing);
  data.pdfSessions.set("pdf-metadata", { name: "preserve session metadata" });
  return () => {
    expect(data.files).toEqual(new Map<string, unknown>([
      ["stored-key", metadata], ["no-body", { name: "preserve clean metadata" }],
    ]));
    expect(data.pdfBlobs.size).toBe(0);
    expect(data.recents.get("files")).toEqual(listing);
    expect(data.pdfSessions.get("pdf-metadata")).toEqual({ name: "preserve session metadata" });
  };
}

it("does not publish the file-body migration flag after an aborted durable preference read", async () => {
  let failPreferenceRead = true;
  const reads: string[] = [];
  const fake = database(({ store, operation, key }) => {
    if (store !== "kv" || operation !== "get" || key !== "preferences") return undefined;
    reads.push(key);
    return failPreferenceRead ? "commit" : undefined;
  });
  const assertBodyProjection = seedLegacyMigration(fake.data);
  fake.data.kv.set("preferences", { keepFileCopies: true, theme: "dark" });
  vi.resetModules();
  vi.stubGlobal("indexedDB", fake.indexedDB);

  let storage = await import("../../src/core/storage");
  await storage.migrateFileBodies();
  const flagAfterAbort = fake.data.kv.get("migration:file-bodies-v1");
  const prefsAfterAbort = fake.data.kv.get("preferences");
  assertBodyProjection();

  failPreferenceRead = false;
  vi.resetModules();
  storage = await import("../../src/core/storage");
  await storage.migrateFileBodies();
  assertBodyProjection();
  expect({
    flagAfterAbort,
    prefsAfterAbort,
    finalFlag: fake.data.kv.get("migration:file-bodies-v1"),
    finalPrefs: fake.data.kv.get("preferences"),
    reads: reads.length,
  }).toEqual({
    flagAfterAbort: undefined,
    prefsAfterAbort: { keepFileCopies: true, theme: "dark" },
    finalFlag: true,
    finalPrefs: { theme: "dark" },
    reads: 2,
  });
});

it("treats a successfully absent durable preference as no work, not a read error", async () => {
  const fake = database(() => undefined);
  const assertBodyProjection = seedLegacyMigration(fake.data);
  vi.resetModules();
  vi.stubGlobal("indexedDB", fake.indexedDB);
  const storage = await import("../../src/core/storage");
  await storage.migrateFileBodies();
  assertBodyProjection();
  expect(fake.data.kv.has("preferences")).toBe(false);
  expect(fake.data.kv.get("migration:file-bodies-v1")).toBe(true);
});
