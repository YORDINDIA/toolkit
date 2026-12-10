// Local persistence. IndexedDB `everything-local` v3 with an in-memory fallback.
// The database name is intentionally kept unchanged through the ToolKit rename:
// renaming it would orphan existing preferences, favorites, recents, and projects.
// File contents are never stored. Only metadata (names, sizes, times, tool ids, thumbnails) is kept.

import { DEFAULT_PREFERENCES, type Preferences, type RecentFileRecord } from "./types";

export const DB_NAME = "everything-local";
export const DB_VERSION = 3;
export const STORE_NAMES = [
  "kv", "favorites", "recents", "projects", "files", "pdfSessions", "pdfBlobs",
] as const;
export type StoreName = (typeof STORE_NAMES)[number];

const KV_PREFERENCES = "preferences";
const FAVORITES_KEY = "list";
const RECENT_TOOLS_KEY = "tools";
const RECENT_FILES_KEY = "files";

export const RECENT_FILE_PER_CALL_LIMIT = 12;
export const RECENT_FILE_TOTAL_LIMIT = 24;
export const THUMB_MAX_SIDE = 240;
export const THUMB_QUALITY = 0.72;
export const THUMB_MAX_BYTES = 60 * 1024 * 1024;

export interface ProjectRecord {
  id: string;
  name: string;
  toolId: string;
  data?: unknown;
  updatedAt: number;
}

export interface PdfSessionRecord {
  id: string;
  name: string;
  pageCount?: number;
  data?: unknown;
  updatedAt: number;
}

export interface AddRecentFileOptions {
  /** Override the stored thumbnail. Use `null` to skip thumbnail generation. */
  thumb?: string | null;
}

export interface StorageEstimate {
  usage: number;
  quota: number;
  records: number;
}

interface StoredRecord {
  key: string;
  value: unknown;
}

// Memory mirror. Used exclusively when IndexedDB is unavailable and as a
// read fallback when an IndexedDB operation fails.
const memory = new Map<StoreName, Map<string, unknown>>();

function memStore(store: StoreName): Map<string, unknown> {
  let map = memory.get(store);
  if (!map) {
    map = new Map<string, unknown>();
    memory.set(store, map);
  }
  return map;
}

/** True when this browser has IndexedDB. An open failure is handled where the result is checked. */
function hasIndexedDb(): boolean {
  return typeof indexedDB !== "undefined";
}

// The pending or open database. Cleared after a failed or blocked open, so the next call retries.
let dbPromise: Promise<IDBDatabase | null> | null = null;

/**
 * Return the shared database promise. Concurrent calls share one open request.
 * A failed or blocked open resolves null for the call that hit it and clears the cache.
 * A connection that arrives after a blocked result is closed at once.
 */
function openDb(): Promise<IDBDatabase | null> {
  if (typeof indexedDB === "undefined") return Promise.resolve(null);
  if (dbPromise) return dbPromise;
  let request: IDBOpenDBRequest;
  try {
    request = indexedDB.open(DB_NAME, DB_VERSION);
  } catch {
    // Not cached: the next call opens again.
    return Promise.resolve(null);
  }
  let settled = false;
  let owner: Promise<IDBDatabase | null> | null = null;
  let settle: (db: IDBDatabase | null) => void = () => undefined;
  // Clear the cache only while this request still owns it, so a newer open is not cleared.
  const failOpen = () => {
    settled = true;
    if (dbPromise === owner) dbPromise = null;
    settle(null);
  };
  owner = new Promise<IDBDatabase | null>((resolve) => { settle = resolve; });
  dbPromise = owner;
  request.onupgradeneeded = () => {
    const db = request.result;
    for (const store of STORE_NAMES) {
      if (!db.objectStoreNames.contains(store)) {
        db.createObjectStore(store, { keyPath: "key" });
      }
    }
  };
  request.onsuccess = () => {
    const db = request.result;
    if (settled) {
      // Late success after a blocked result. No caller holds this connection.
      db.close();
      return;
    }
    settled = true;
    settle(db);
  };
  request.onerror = () => { if (!settled) failOpen(); };
  request.onblocked = () => { if (!settled) failOpen(); };
  return owner;
}

async function readRequest<T>(
  store: StoreName,
  make: (objectStore: IDBObjectStore) => IDBRequest<T>,
): Promise<T | null> {
  const db = await openDb();
  if (!db) return null;
  return new Promise<T | null>((resolve) => {
    try {
      const tx = db.transaction(store, "readonly");
      const request = make(tx.objectStore(store));
      let value: T | null = null;
      request.onsuccess = () => { value = request.result; };
      tx.oncomplete = () => resolve(value);
      tx.onerror = () => resolve(null);
      tx.onabort = () => resolve(null);
    } catch {
      resolve(null);
    }
  });
}

async function writeTx(store: StoreName, make: (objectStore: IDBObjectStore) => void): Promise<boolean> {
  const db = await openDb();
  if (!db) return false;
  return new Promise<boolean>((resolve) => {
    try {
      const tx = db.transaction(store, "readwrite");
      make(tx.objectStore(store));
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => resolve(false);
      tx.onabort = () => resolve(false);
    } catch {
      resolve(false);
    }
  });
}

/** Read one value from a store, returning `fallback` when absent or unavailable. */
export async function readLocal<T>(store: StoreName, key: string, fallback: T): Promise<T> {
  const mirror = memStore(store);
  // Without IndexedDB, the mirror is the only store.
  if (!hasIndexedDb()) return mirror.has(key) ? (mirror.get(key) as T) : fallback;
  const record = await readRequest<StoredRecord | undefined>(store, (os) => os.get(key));
  // A failed read falls back to the mirror. A missing row is a missing value.
  if (record === null) return mirror.has(key) ? (mirror.get(key) as T) : fallback;
  return record && record.value !== undefined ? (record.value as T) : fallback;
}

/** Write one value to a store. Also mirrors the value in memory. */
export async function writeLocal(store: StoreName, key: string, value: unknown): Promise<boolean> {
  memStore(store).set(key, value);
  return writeTx(store, (os) => { os.put({ key, value } satisfies StoredRecord); });
}

/** Delete one key from a store and its memory mirror. */
export async function deleteLocal(store: StoreName, key: string): Promise<boolean> {
  memStore(store).delete(key);
  return writeTx(store, (os) => { os.delete(key); });
}

/** Return every stored value in a store, preferring IndexedDB. */
export async function readAllLocal<T>(store: StoreName): Promise<T[]> {
  if (!hasIndexedDb()) return [...memStore(store).values()] as T[];
  const records = await readRequest<StoredRecord[]>(store, (os) => os.getAll());
  // A failed read falls back to the mirror. A successful empty read returns [].
  if (records === null) return [...memStore(store).values()] as T[];
  return records.map((record) => record.value as T);
}

/** Remove all keys in a store. */
export async function clearStore(store: StoreName): Promise<boolean> {
  memStore(store).clear();
  return writeTx(store, (os) => { os.clear(); });
}

function asStringList(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : [];
}

/* -------------------------------------------------------------------------- */
/* Preferences                                                                 */
/* -------------------------------------------------------------------------- */

export async function getPreferences(): Promise<Preferences> {
  await migrateFileBodies();
  const stored = await readLocal<Partial<Preferences>>("kv", KV_PREFERENCES, {});
  const theme = stored.theme;
  return {
    ...DEFAULT_PREFERENCES,
    ...stored,
    theme: theme === "light" || theme === "dark" || theme === "system" ? theme : DEFAULT_PREFERENCES.theme,
    exportFormats: { ...DEFAULT_PREFERENCES.exportFormats, ...(stored.exportFormats ?? {}) },
    locale: typeof stored.locale === "string" && stored.locale ? stored.locale : DEFAULT_PREFERENCES.locale,
  };
}

export async function setPreferences(patch: Partial<Preferences>): Promise<Preferences> {
  const next = { ...(await getPreferences()), ...patch };
  await writeLocal("kv", KV_PREFERENCES, next);
  return next;
}

/* -------------------------------------------------------------------------- */
/* Favorites and recent tools                                                  */
/* -------------------------------------------------------------------------- */

export async function getFavorites(): Promise<string[]> {
  return asStringList(await readLocal<unknown>("favorites", FAVORITES_KEY, []));
}

export async function addFavorite(toolId: string): Promise<string[]> {
  if (!toolId) return getFavorites();
  const list = await getFavorites();
  if (!list.includes(toolId)) list.unshift(toolId);
  await writeLocal("favorites", FAVORITES_KEY, list);
  return list;
}

export async function removeFavorite(toolId: string): Promise<string[]> {
  const list = (await getFavorites()).filter((id) => id !== toolId);
  await writeLocal("favorites", FAVORITES_KEY, list);
  return list;
}

export async function getRecentTools(): Promise<string[]> {
  return asStringList(await readLocal<unknown>("recents", RECENT_TOOLS_KEY, []));
}

export async function pushRecentTool(toolId: string): Promise<string[]> {
  if (!toolId) return getRecentTools();
  const list = [toolId, ...(await getRecentTools()).filter((id) => id !== toolId)].slice(0, RECENT_FILE_PER_CALL_LIMIT);
  await writeLocal("recents", RECENT_TOOLS_KEY, list);
  return list;
}

/**
 * Deletes the recent tools list. Returns false when the delete fails.
 * Without IndexedDB the list lives only in the memory mirror, which this function clears, so the result is true.
 */
export async function clearRecentTools(): Promise<boolean> {
  const deleted = await deleteLocal("recents", RECENT_TOOLS_KEY);
  // No IndexedDB in this browser: nothing persisted remains, so the result is true.
  return deleted || !hasIndexedDb();
}

/* -------------------------------------------------------------------------- */
/* Recent files                                                                */
/* -------------------------------------------------------------------------- */

function fileKind(file: File): string {
  const type = file.type || "";
  if (type.startsWith("image/")) return "image";
  if (type.startsWith("video/")) return "video";
  if (type.startsWith("audio/")) return "audio";
  if (type === "application/pdf" || /\.pdf$/i.test(file.name)) return "pdf";
  if (/\.(csv|tsv|json|xml|ya?ml|txt|md|log|svg)$/i.test(file.name)) return "text";
  if (/\.(zip|gz|tar|7z)$/i.test(file.name)) return "archive";
  return "file";
}

function fileFormat(file: File): string {
  const ext = /\.([a-z0-9]{1,8})$/i.exec(file.name)?.[1];
  if (ext) return ext.toLowerCase();
  const subtype = (file.type || "").split("/")[1] || "bin";
  return subtype.split(";")[0].toLowerCase();
}

function blobToDataUrl(blob: Blob): Promise<string> {
  if (typeof FileReader === "undefined") return Promise.reject(new Error("FileReader unavailable"));
  return new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error ?? new Error("Thumbnail read failed"));
    reader.readAsDataURL(blob);
  });
}

function loadImageElement(file: File): Promise<HTMLImageElement> {
  return new Promise<HTMLImageElement>((resolve, reject) => {
    if (typeof document === "undefined" || typeof URL.createObjectURL !== "function") {
      reject(new Error("Image decoding unavailable"));
      return;
    }
    const url = URL.createObjectURL(file);
    const image = new Image();
    image.onload = () => { URL.revokeObjectURL(url); resolve(image); };
    image.onerror = () => { URL.revokeObjectURL(url); reject(new Error("Image decode failed")); };
    image.src = url;
  });
}

/** Generate a small JPEG data URL. Large files and non-images are skipped. */
export async function makeThumbnail(file: File): Promise<string | undefined> {
  if (!file || file.size > THUMB_MAX_BYTES) return undefined;
  const type = file.type || "";
  if (!type.startsWith("image/") || /svg/i.test(type)) return undefined;
  try {
    const source: ImageBitmap | HTMLImageElement =
      typeof createImageBitmap === "function"
        ? await createImageBitmap(file)
        : await loadImageElement(file);
    const width = "width" in source ? source.width : 0;
    const height = "height" in source ? source.height : 0;
    const naturalWidth = "naturalWidth" in source ? source.naturalWidth : 0;
    const naturalHeight = "naturalHeight" in source ? source.naturalHeight : 0;
    const w = width || naturalWidth;
    const h = height || naturalHeight;
    if (!w || !h) return undefined;
    const scale = Math.min(1, THUMB_MAX_SIDE / Math.max(w, h));
    const tw = Math.max(1, Math.round(w * scale));
    const th = Math.max(1, Math.round(h * scale));
    let canvas: OffscreenCanvas | HTMLCanvasElement;
    if (typeof OffscreenCanvas !== "undefined") {
      canvas = new OffscreenCanvas(tw, th);
    } else if (typeof document !== "undefined") {
      canvas = document.createElement("canvas");
      canvas.width = tw;
      canvas.height = th;
    } else {
      return undefined;
    }
    const ctx = canvas.getContext("2d") as
      | OffscreenCanvasRenderingContext2D
      | CanvasRenderingContext2D
      | null;
    if (!ctx) return undefined;
    ctx.drawImage(source as CanvasImageSource, 0, 0, tw, th);
    if ("convertToBlob" in canvas) {
      const blob = await canvas.convertToBlob({ type: "image/jpeg", quality: THUMB_QUALITY });
      return blobToDataUrl(blob);
    }
    return (canvas as HTMLCanvasElement).toDataURL("image/jpeg", THUMB_QUALITY);
  } catch {
    return undefined;
  }
}

export async function getRecentFiles(): Promise<RecentFileRecord[]> {
  await migrateFileBodies();
  // The recents list decides what is listed. Rows outside the list are never listed.
  // The scan of every file row runs only when the list was never written.
  const stored = await readLocal<unknown>("recents", RECENT_FILES_KEY, null);
  if (Array.isArray(stored)) {
    const ids = asStringList(stored);
    const records = await Promise.all(
      ids.map((id) => readLocal<RecentFileRecord | null>("files", id, null)),
    );
    return records.filter((record): record is RecentFileRecord => Boolean(record));
  }
  return (await readAllLocal<RecentFileRecord>("files"))
    .sort((a, b) => b.openedAt - a.openedAt)
    .slice(0, RECENT_FILE_TOTAL_LIMIT);
}

export async function addRecentFile(
  file: File,
  toolId: string,
  opts?: AddRecentFileOptions,
): Promise<RecentFileRecord | null>;
export async function addRecentFile(
  files: File[],
  toolId: string,
  opts?: AddRecentFileOptions,
): Promise<RecentFileRecord[] | null>;
export async function addRecentFile(
  input: File | File[],
  toolId: string,
  opts: AddRecentFileOptions = {},
): Promise<RecentFileRecord | RecentFileRecord[] | null> {
  const files = (Array.isArray(input) ? input : [input]).slice(0, RECENT_FILE_PER_CALL_LIMIT);
  const preferences = await getPreferences();
  const records: RecentFileRecord[] = [];
  const saved: RecentFileRecord[] = [];
  // Set when a row write fails with IndexedDB present. The call then returns null.
  let rowWriteFailed = false;

  for (const file of files) {
    if (!file) continue;
    const thumb = opts.thumb === null
      ? undefined
      : opts.thumb ?? (preferences.rememberFiles ? await makeThumbnail(file) : undefined);
    const record: RecentFileRecord = {
      id: createRecordId(),
      name: file.name || "untitled",
      size: file.size,
      type: file.type || "application/octet-stream",
      kind: fileKind(file),
      format: fileFormat(file),
      toolId,
      openedAt: Date.now(),
      ...(thumb ? { thumb } : {}),
    };
    records.push(record);
    // A row that fails to write is not listed, so the list names only rows the store holds.
    // Without IndexedDB, writeLocal reports false and the memory mirror is the only store.
    if (!preferences.rememberFiles || (await writeLocal("files", record.id, record)) || !hasIndexedDb()) saved.push(record);
    else rowWriteFailed = true;
  }

  if (preferences.rememberFiles && saved.length) {
    const existing = await getRecentFiles();
    const seen = new Set(saved.map((record) => record.id));
    const merged = [...saved, ...existing.filter((record) => !seen.has(record.id))]
      .sort((a, b) => b.openedAt - a.openedAt)
      .slice(0, RECENT_FILE_TOTAL_LIMIT);
    const keep = new Set(merged.map((record) => record.id));
    // A row whose prune delete fails stays in the list, so the list names every row the store still holds.
    const failed: string[] = [];
    for (const record of existing) {
      if (keep.has(record.id)) continue;
      if (!(await deleteLocal("files", record.id)) && hasIndexedDb()) failed.push(record.id);
    }
    await writeLocal("recents", RECENT_FILES_KEY, [...merged.map((record) => record.id), ...failed]);
  }

  if (rowWriteFailed) return null;
  return Array.isArray(input) ? records : records[0];
}

/**
 * Removes one recent file row and its list entry. Returns false when the row
 * delete or the list write fails. The list keeps the row when the delete fails.
 */
export async function removeRecentFile(id: string): Promise<boolean> {
  const persistent = hasIndexedDb();
  const ids = (await getRecentFiles()).filter((record) => record.id !== id).map((record) => record.id);
  if (!(await deleteLocal("files", id)) && persistent) return false;
  return (await writeLocal("recents", RECENT_FILES_KEY, ids)) || !persistent;
}

/**
 * Deletes every row in the files store, including rows the recents list does not name.
 * Stops at the first failed delete and returns false. The recents list then keeps only
 * the rows that remain, so the list and the store agree. Without IndexedDB, rows exist
 * only in the memory mirror, which this function clears, so the result is true.
 */
export async function clearRecentFiles(): Promise<boolean> {
  const persistent = hasIndexedDb();
  const stored: StoredRecord[] | null = persistent
    ? await readRequest<StoredRecord[]>("files", (os) => os.getAll())
    : [];
  if (stored === null) return false;
  const ids = new Set<string>([
    ...stored.map((record) => record.key),
    ...(persistent ? [] : memStore("files").keys()),
    ...asStringList(await readLocal<unknown>("recents", RECENT_FILES_KEY, [])),
  ]);
  const order = [...ids];
  for (let index = 0; index < order.length; index += 1) {
    if ((await deleteLocal("files", order[index])) || !persistent) continue;
    await writeLocal("recents", RECENT_FILES_KEY, order.slice(index));
    return false;
  }
  // A failed IndexedDB put can leave an unlisted row only in the fallback mirror.
  memStore("files").clear();
  // Every row is gone. A failed list write does not fail the clear: getRecentFiles drops stale ids.
  await writeLocal("recents", RECENT_FILES_KEY, []);
  return true;
}

/* -------------------------------------------------------------------------- */
/* One-time migration: delete stored file bodies                               */
/* -------------------------------------------------------------------------- */

/** Read every row in a store from IndexedDB, with its key. Returns null when the read fails, so an empty store is not confused with a failed read. */
async function readStoredRows(store: StoreName): Promise<StoredRecord[] | null> {
  return readRequest<StoredRecord[]>(store, (os) => os.getAll());
}

function hasBlob(value: unknown): value is RecentFileRecord & { blob: unknown } {
  return Boolean(value) && typeof value === "object" && "blob" in (value as object);
}

/**
 * Remove the blob from one row in a single readwrite transaction. The row is written only
 * when it still exists and still has a blob, so a row deleted by another tab is not recreated.
 * The row keeps its stored key.
 */
async function stripBlobFromRow(key: string): Promise<boolean> {
  const db = await openDb();
  if (!db) return false;
  return new Promise<boolean>((resolve) => {
    try {
      const tx = db.transaction("files", "readwrite");
      const objectStore = tx.objectStore("files");
      const request = objectStore.get(key);
      request.onsuccess = () => {
        const row = request.result as StoredRecord | undefined;
        if (!row || !hasBlob(row.value)) return;
        const { blob: _body, ...metadata } = row.value;
        objectStore.put({ key, value: metadata } satisfies StoredRecord);
      };
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => resolve(false);
      tx.onabort = () => resolve(false);
    } catch {
      resolve(false);
    }
  });
}

const FILE_BODY_MIGRATION_KEY = "migration:file-bodies-v1";
let fileBodyMigration: Promise<void> | null = null;

/**
 * Delete every stored file body and keep the history metadata. Runs once per
 * browser profile, guarded by a flag in the kv store. Later calls reuse the
 * same promise, so the migration runs at most once per page load.
 */
export function migrateFileBodies(): Promise<void> {
  if (!fileBodyMigration) {
    fileBodyMigration = runFileBodyMigration().catch(() => undefined);
  }
  return fileBodyMigration;
}

async function runFileBodyMigration(): Promise<void> {
  if (await readLocal<boolean>("kv", FILE_BODY_MIGRATION_KEY, false)) return;

  // Every write below must succeed. Any failure leaves the flag unset, so the next load retries.
  let complete = true;
  const persistent = hasIndexedDb();

  if (persistent) {
    // A failed read leaves the flag unset. Each stored row is stripped under its own key.
    const rows = await readStoredRows("files");
    if (rows === null) {
      complete = false;
    } else {
      for (const row of rows) {
        if (!hasBlob(row.value)) continue;
        if (!(await stripBlobFromRow(row.key))) complete = false;
      }
    }
  } else {
    // No IndexedDB: the memory mirror holds the rows.
    const mirror = memStore("files");
    for (const [key, value] of [...mirror]) {
      if (!hasBlob(value)) continue;
      const { blob: _body, ...metadata } = value;
      mirror.set(key, metadata);
    }
  }

  // pdfBlobs holds file bodies. No code path writes to it in this version.
  if (!(await clearStore("pdfBlobs"))) complete = false;

  // A failed durable read is not an absent preference. Do not publish the
  // migration flag on a fallback value: a later load must retry the cleanup.
  const preferenceRow = persistent
    ? await readRequest<StoredRecord | undefined>("kv", (os) => os.get(KV_PREFERENCES))
    : undefined;
  if (preferenceRow === null) return;
  const stored = persistent
    ? (preferenceRow?.value ?? {}) as Record<string, unknown>
    : await readLocal<Record<string, unknown>>("kv", KV_PREFERENCES, {});
  if ("keepFileCopies" in stored) {
    const { keepFileCopies: _removed, ...rest } = stored;
    if (!(await writeLocal("kv", KV_PREFERENCES, rest))) complete = false;
  }

  if (!complete) return;
  await writeLocal("kv", FILE_BODY_MIGRATION_KEY, true);
}

function createRecordId(): string {
  const random = typeof crypto !== "undefined" && "randomUUID" in crypto
    ? crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  return `file-${random}`;
}

/* -------------------------------------------------------------------------- */
/* Projects and PDF sessions                                                   */
/* -------------------------------------------------------------------------- */

export async function getProjects(): Promise<ProjectRecord[]> {
  return (await readLocal<ProjectRecord[]>("projects", FAVORITES_KEY, []))
    .filter((project) => Boolean(project && project.id))
    .sort((a, b) => b.updatedAt - a.updatedAt);
}

export async function saveProject(project?: ProjectRecord | ProjectRecord[]): Promise<void> {
  if (!project) return;
  const incoming = Array.isArray(project) ? project : [project];
  if (!incoming.length) return;
  const projects = await getProjects();
  for (const item of incoming) {
    if (!item || !item.id) continue;
    const index = projects.findIndex((existing) => existing.id === item.id);
    if (index >= 0) projects[index] = item;
    else projects.push(item);
  }
  await writeLocal("projects", FAVORITES_KEY, projects.slice(0, 60));
}

export async function removeProject(id: string): Promise<void> {
  const projects = (await getProjects()).filter((project) => project.id !== id);
  await writeLocal("projects", FAVORITES_KEY, projects);
}

export async function savePdfSession(session: PdfSessionRecord): Promise<void> {
  if (!session || !session.id) return;
  await writeLocal("pdfSessions", session.id, session);
}

export async function getPdfSession(id: string): Promise<PdfSessionRecord | undefined> {
  return (await readLocal<PdfSessionRecord | null>("pdfSessions", id, null)) ?? undefined;
}

export async function getPdfSessions(): Promise<PdfSessionRecord[]> {
  return (await readAllLocal<PdfSessionRecord>("pdfSessions"))
    .sort((a, b) => b.updatedAt - a.updatedAt);
}

/* -------------------------------------------------------------------------- */
/* Estimates and erasure                                                       */
/* -------------------------------------------------------------------------- */

export async function estimateStorage(): Promise<StorageEstimate> {
  let usage = 0;
  let quota = 0;
  try {
    if (typeof navigator !== "undefined" && navigator.storage?.estimate) {
      const estimate = await navigator.storage.estimate();
      usage = estimate.usage ?? 0;
      quota = estimate.quota ?? 0;
    }
  } catch {
    // Optional API. Fall through to a local approximation.
  }
  let records = 0;
  let approximated = 0;
  for (const store of STORE_NAMES) {
    const values = await readAllLocal<unknown>(store);
    records += values.length;
    for (const value of values) {
      try {
        approximated += JSON.stringify(value)?.length ?? 0;
      } catch {
        approximated += 128;
      }
    }
  }
  return { usage: usage || approximated, quota, records };
}

/**
 * Clears every store. Returns true only when every store clear succeeds. Every store is
 * attempted even after a failure. Without IndexedDB, nothing persists and the memory
 * mirror is already empty, so the result is true.
 */
export async function eraseAllLocalData(): Promise<boolean> {
  memory.clear();
  let cleared = true;
  // Without IndexedDB, no store exists and nothing persisted remains.
  if (hasIndexedDb()) {
    for (const store of STORE_NAMES) {
      if (!(await clearStore(store))) cleared = false;
    }
  }
  if (!eraseInvoiceDrafts()) cleared = false;
  return cleared;
}

/** Remove invoice drafts (toolkit:doc:* and legacy lk:doc:*) from localStorage. Returns false when a removal throws. */
function eraseInvoiceDrafts(): boolean {
  if (typeof localStorage === "undefined") return true;
  let keys: string[];
  try {
    keys = Object.keys(localStorage).filter((key) => key.startsWith("toolkit:doc:") || key.startsWith("lk:doc:"));
  } catch {
    return false;
  }
  let ok = true;
  for (const key of keys) {
    try {
      localStorage.removeItem(key);
    } catch {
      ok = false;
    }
  }
  return ok;
}
