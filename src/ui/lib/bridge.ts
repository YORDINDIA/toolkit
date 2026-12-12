// Bridges UI to the core modules directly via core/registry.ts and dynamic imports.

import {
  DEFAULT_PREFERENCES,
  type CategoryId,
  type CategoryMeta,
  type Preferences,
  type RecentFileRecord,
  type ToolSpec,
} from "../../core/types";
import {
  CATEGORY_META as CORE_CATEGORY_META,
  FEATURED_IDS as CORE_FEATURED_IDS,
  MOST_USED_IDS as CORE_MOST_USED_IDS,
  POPULAR_IDS as CORE_POPULAR_IDS,
  TOOL_BY_ID as CORE_TOOL_BY_ID,
  TOOLS as CORE_TOOLS,
  findTool as coreFindTool,
  toolsForCategory as coreToolsForCategory,
} from "../../core/registry";
import * as coreStorage from "../../core/storage";
import * as coreSearch from "../../core/search";
import * as coreI18n from "../../core/i18n";
import * as coreShortcuts from "../../core/shortcuts";
import { SURFACE_LOADERS } from "../../core/surface-manifest.generated";
import { getSurface, registerSurface, type FeatureSurface } from "../../core/ui-contract";
import { categoryVisual } from "./categoryMeta";

/* ------------------------------ public types ------------------------------ */

export interface RegistryApi {
  CATEGORY_META: CategoryMeta[];
  TOOLS: ToolSpec[];
  TOOL_BY_ID: Map<string, ToolSpec> | Record<string, ToolSpec>;
  findTool: (id: string) => ToolSpec | undefined;
  toolsForCategory: (id: CategoryId) => ToolSpec[];
  FEATURED_IDS: string[];
  MOST_USED_IDS: string[];
  POPULAR_IDS: string[];
}

export interface SearchItem {
  id: string;
  group: string;
  label: string;
  subtitle?: string;
  href?: string;
  toolId?: string;
  categoryId?: string;
  kind: string;
  score: number;
}
export interface SearchGroup { id: string; label: string; items: SearchItem[] }
export interface SearchResult { groups: SearchGroup[]; items: SearchItem[]; total: number }
export interface SearchContext {
  tools: ToolSpec[];
  categories: CategoryMeta[];
  favorites?: string[];
  recentTools?: string[];
  recentFiles?: RecentFileRecord[];
  locale?: string;
  limit?: number;
}

export interface ShortcutHandlers {
  onSearch?: () => void;
  onOpen?: () => void;
  onPaste?: () => void;
  onShortcuts?: () => void;
  onHome?: () => void;
  onEscape?: () => void;
  onClose?: () => void;
  onFocusSearch?: () => void;
  onSlash?: () => void;
  onToggleTheme?: () => void;
  onRun?: () => void;
  onCancel?: () => void;
  onSave?: () => void;
  onExport?: () => void;
  onUndo?: () => void;
  onRedo?: () => void;
}

export interface StorageEstimate { usage: number; quota: number; records: number }
export interface ProjectRecord { id: string; name: string; toolId: string; data?: unknown; updatedAt: number }

function normalizeCategories(categories: CategoryMeta[]): CategoryMeta[] {
  return categories.map((cat) => {
    const visual = categoryVisual(cat.id);
    return {
      ...cat,
      accent: visual.accent,
      tint: cat.tint || visual.tint,
    };
  });
}

function buildCoreRegistry(): RegistryApi {
  return {
    CATEGORY_META: normalizeCategories(CORE_CATEGORY_META),
    TOOLS: CORE_TOOLS,
    TOOL_BY_ID: CORE_TOOL_BY_ID,
    findTool: coreFindTool,
    toolsForCategory: coreToolsForCategory,
    FEATURED_IDS: CORE_FEATURED_IDS,
    MOST_USED_IDS: CORE_MOST_USED_IDS,
    POPULAR_IDS: CORE_POPULAR_IDS,
  };
}

/* ---------------------------- fallback modules ---------------------------- */

function fallbackStorage() {
  const read = <T,>(key: string, fallback: T): T => {
    try {
      const raw = localStorage.getItem(`toolkit.${key}`);
      if (raw !== null) return JSON.parse(raw) as T;
      // One-time migration from the local.kit storage prefix.
      const legacy = localStorage.getItem(`local.kit.${key}`);
      if (legacy === null) return fallback;
      try { localStorage.setItem(`toolkit.${key}`, legacy); localStorage.removeItem(`local.kit.${key}`); } catch { /* quota */ }
      return JSON.parse(legacy) as T;
    } catch { return fallback; }
  };
  const write = (key: string, value: unknown) => {
    try { localStorage.setItem(`toolkit.${key}`, JSON.stringify(value)); } catch { /* quota */ }
  };
  let prefs = read<Preferences>("preferences", DEFAULT_PREFERENCES);
  return {
    getPreferences: async () => prefs,
    setPreferences: async (patch: Partial<Preferences>) => { prefs = { ...prefs, ...patch }; write("preferences", prefs); return prefs; },
    getFavorites: async () => read<string[]>("favorites", []),
    addFavorite: async (id: string) => { const next = [...new Set([id, ...read<string[]>("favorites", [])])]; write("favorites", next); return next; },
    removeFavorite: async (id: string) => { const next = read<string[]>("favorites", []).filter((v) => v !== id); write("favorites", next); return next; },
    getRecentTools: async () => read<string[]>("recentTools", []),
    pushRecentTool: async (id: string) => { const next = [id, ...read<string[]>("recentTools", []).filter((v) => v !== id)].slice(0, 12); write("recentTools", next); return next; },
    getRecentFiles: async () => read<RecentFileRecord[]>("recentFiles", []),
    addRecentFile: async (file: File | File[], toolId: string) => {
      const incoming = Array.isArray(file) ? file : [file];
      const records: RecentFileRecord[] = incoming.map((item, index) => ({
        id: `${Date.now()}-${index}`, name: item.name, size: item.size, type: item.type,
        kind: item.type.startsWith("image/") ? "image" : "file",
        format: item.name.split(".").pop() ?? "file", toolId, openedAt: Date.now(),
      }));
      write("recentFiles", [...records, ...read<RecentFileRecord[]>("recentFiles", [])].slice(0, 24));
      return Array.isArray(file) ? records : records[0];
    },
    saveProject: async (_record?: ProjectRecord | ProjectRecord[]) => undefined,
    getProjects: async () => [] as ProjectRecord[],
    estimateStorage: async (): Promise<StorageEstimate> => ({ usage: 0, quota: 0, records: 0 }),
  };
}

// The core module provides these four; the fallback does not, so they are typed here. No stub exists.
type StorageApi = ReturnType<typeof fallbackStorage> & {
  clearRecentTools: () => Promise<boolean>;
  clearRecentFiles: () => Promise<boolean>;
  removeRecentFile: (id: string) => Promise<boolean>;
  eraseAllLocalData: () => Promise<boolean>;
};
type I18nApi = {
  t: (key: string, locale?: string, vars?: Record<string, string | number>) => string;
  LOCALE_LABELS: Record<string, string>;
  isRTL: (locale: string) => boolean;
};

function interpolate(template: string, vars?: Record<string, string | number>): string {
  if (!vars) return template;
  return template.replace(/\{(\w+)\}/g, (match, name: string) =>
    Object.prototype.hasOwnProperty.call(vars, name) ? String(vars[name]) : match,
  );
}

const fallbackI18n: I18nApi = {
  t: (key, _locale, vars) => {
    const leaf = key.split(".").pop() ?? key;
    const human = leaf.replace(/([A-Z])/g, " $1").replace(/^./, (c) => c.toUpperCase());
    return interpolate(human, vars);
  },
  LOCALE_LABELS: { en: "English", zh: "中文", ja: "日本語", es: "Español", fr: "Français", de: "Deutsch", hi: "हिन्दी", ar: "العربية" },
  isRTL: (locale) => locale === "ar",
};

/* ------------------------------- state ------------------------------------ */

const state: {
  registry: RegistryApi;
  storage: StorageApi;
  i18n: I18nApi;
  search: typeof fallbackSearch | null;
  shortcuts: ((handlers: ShortcutHandlers) => void | (() => void)) | null;
} = {
  registry: buildCoreRegistry(),
  storage: { ...fallbackStorage(), ...(coreStorage as unknown as Partial<StorageApi>) } as StorageApi,
  i18n: {
    t: coreI18n.t,
    LOCALE_LABELS: coreI18n.LOCALE_LABELS,
    isRTL: coreI18n.isRTL,
  },
  search: coreSearch as unknown as typeof fallbackSearch,
  shortcuts: coreShortcuts.installGlobalShortcuts,
};

export function registry(): RegistryApi { return state.registry; }
export function i18n(): I18nApi { return state.i18n; }

export function t(key: string, locale = "en", vars?: Record<string, string | number>): string {
  try { return state.i18n.t(key, locale, vars); } catch { return fallbackI18n.t(key, locale, vars); }
}

// This is a small loader table; importing it does not fetch any tool surface.
const surfaceLoaders: Partial<Record<string, () => Promise<{ default: FeatureSurface }>>> = SURFACE_LOADERS;
const surfaceLoads = new Map<string, { promise: Promise<void>; ready: boolean }>();

export function isToolSurfaceReady(impl: string): boolean {
  return surfaceLoads.get(impl)?.ready ?? false;
}

export function getRegisteredSurface(impl: string): FeatureSurface | undefined {
  return getSurface(impl);
}

/** Only the active tool needs its optional custom surface. All other routes are independent. */
export function loadToolSurface(impl: string): Promise<void> {
  const pending = surfaceLoads.get(impl);
  if (pending) return pending.promise;
  const entry = { ready: false, promise: (async () => {
    try {
      const loader = surfaceLoaders[impl];
      if (loader) {
        // Registration continues in the background even if the caller stops
        // waiting, so a slow chunk still becomes the surface on a later visit.
        const loaded = loader().then((surface) => {
          if (typeof surface?.default === "function") registerSurface(impl, surface.default);
          return surface;
        }, () => undefined);
        // The waiting caller never blocks longer than the timeout. A chunk
        // that never settles falls back to the generic workspace.
        await Promise.race([
          loaded,
          new Promise<undefined>((resolve) => { window.setTimeout(() => resolve(undefined), 5000); }),
        ]);
      }
    } catch {
      // Preserve the generic workspace fallback for an unavailable custom surface.
    }
  })().then(() => { entry.ready = true; }) };
  surfaceLoads.set(impl, entry);
  return entry.promise;
}

/* ------------------------------ storage API -------------------------------- */

export const storage = {
  prefs: async (): Promise<Preferences> => {
    try { return (await state.storage.getPreferences()) ?? DEFAULT_PREFERENCES; } catch { return DEFAULT_PREFERENCES; }
  },
  setPrefs: async (patch: Partial<Preferences>): Promise<Preferences> => {
    try { return await state.storage.setPreferences(patch); } catch { return patch as Preferences; }
  },
  favorites: async (): Promise<string[]> => {
    try { return (await state.storage.getFavorites()) ?? []; } catch { return []; }
  },
  addFavorite: async (id: string): Promise<string[]> => {
    try { return (await state.storage.addFavorite(id)) ?? [id]; } catch { return [id]; }
  },
  removeFavorite: async (id: string): Promise<string[]> => {
    try { return (await state.storage.removeFavorite(id)) ?? []; } catch { return []; }
  },
  recentTools: async (): Promise<string[]> => {
    try { return (await state.storage.getRecentTools()) ?? []; } catch { return []; }
  },
  pushRecentTool: async (id: string): Promise<string[]> => {
    try { return (await state.storage.pushRecentTool(id)) ?? [id]; } catch { return [id]; }
  },
  clearRecentTools: async (): Promise<boolean> => { try { return await state.storage.clearRecentTools(); } catch { return false; } },
  recentFiles: async (): Promise<RecentFileRecord[]> => {
    try { return (await state.storage.getRecentFiles()) ?? []; } catch { return []; }
  },
  addRecentFile: async (files: File | File[], toolId: string) => {
    try { return await state.storage.addRecentFile(files, toolId); } catch { return null; }
  },
  removeRecentFile: async (id: string): Promise<boolean> => { try { return await state.storage.removeRecentFile(id); } catch { return false; } },
  clearRecentFiles: async (): Promise<boolean> => { try { return await state.storage.clearRecentFiles(); } catch { return false; } },
  estimate: async (): Promise<StorageEstimate> => {
    try { return (await state.storage.estimateStorage()) ?? { usage: 0, quota: 0, records: 0 }; }
    catch { return { usage: 0, quota: 0, records: 0 }; }
  },
  saveProject: async (record: ProjectRecord | ProjectRecord[]): Promise<void> => {
    try { await state.storage.saveProject(record); } catch { /* noop */ }
  },
  projects: async (): Promise<ProjectRecord[]> => {
    try { return (await state.storage.getProjects()) ?? []; } catch { return []; }
  },
  eraseAll: async (): Promise<boolean> => { try { return await state.storage.eraseAllLocalData(); } catch { return false; } },
};

/* -------------------------------- shortcut API ---------------------------- */

export function installShortcuts(handlers: ShortcutHandlers): () => void {
  if (state.shortcuts) {
    try {
      const cleanup = state.shortcuts(handlers);
      if (typeof cleanup === "function") return cleanup;
    } catch { /* fall through to local listener */ }
  }
  const onKey = (event: KeyboardEvent) => {
    const target = event.target as HTMLElement | null;
    const typing = !!target && (target.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName));
    const mod = event.metaKey || event.ctrlKey;
    const key = event.key.toLowerCase();
    // OneMacApp uses Control+Option+Space as a launcher from any app. The web build
    // keeps the same chord when the page has focus, alongside the standard Cmd/Ctrl+K.
    if (event.ctrlKey && event.altKey && event.code === "Space") { event.preventDefault(); handlers.onSearch?.(); }
    else if (mod && key === "k") { event.preventDefault(); handlers.onSearch?.(); }
    else if (mod && key === "o") { event.preventDefault(); handlers.onOpen?.(); }
    else if (mod && key === "e") { event.preventDefault(); handlers.onExport?.(); }
    else if (mod && event.key === "Enter") { event.preventDefault(); handlers.onRun?.(); }
    else if (event.key === "Escape") {
      if (handlers.onEscape) handlers.onEscape();
      else handlers.onClose?.();
    }
    else if (event.shiftKey && event.key === "?") { event.preventDefault(); handlers.onShortcuts?.(); }
    else if (!typing && event.key === "/") {
      event.preventDefault();
      if (handlers.onSlash) handlers.onSlash();
      else handlers.onFocusSearch?.();
    }
    else if (mod && key === "s") { event.preventDefault(); handlers.onSave?.(); }
  };
  window.addEventListener("keydown", onKey);
  return () => window.removeEventListener("keydown", onKey);
}

/* -------------------------------- search API ------------------------------ */

function fallbackSearch(query: string, ctx: SearchContext): SearchResult {
  const needle = query.trim().toLowerCase();
  const items: SearchItem[] = [];
  const push = (group: string, kind: string, label: string, subtitle: string | undefined, href: string, toolId: string | undefined, score: number, id: string) => {
    items.push({ id: `${group}-${id}`, group, kind, label, subtitle, href, toolId, score });
  };
  const words = needle.split(/\s+/).filter(Boolean);
  const match = (text: string) => words.every((word) => text.toLowerCase().includes(word));
  if (!needle) {
    (ctx.favorites ?? []).slice(0, 5).forEach((id) => {
      const tool = ctx.tools.find((candidate) => candidate.id === id);
      if (tool) push("favorites", "tool", tool.name, tool.description, `/tools/${tool.id}/`, tool.id, 100, tool.id);
    });
    (ctx.recentTools ?? []).slice(0, 5).forEach((id) => {
      const tool = ctx.tools.find((candidate) => candidate.id === id);
      if (tool) push("recent", "tool", tool.name, tool.description, `/tools/${tool.id}/`, tool.id, 90, tool.id);
    });
  } else {
    ctx.tools.forEach((tool) => {
      const title = tool.name.toLowerCase();
      if (match(`${title} ${tool.description} ${tool.keywords.join(" ")}`)) {
        const score = (title.startsWith(needle) ? 120 : 60) + tool.keywords.filter((k) => k.includes(needle)).length;
        push("tools", "tool", tool.name, `${ctx.categories.find((c) => c.id === tool.category)?.label ?? tool.category} · ${tool.description}`, `/tools/${tool.id}/`, tool.id, score, tool.id);
      }
    });
    ctx.categories.forEach((category) => {
      if (match(category.label)) push("categories", "category", category.label, t("palette.toolCount", ctx.locale, { count: category.count }), `/${category.id}/`, undefined, 80, category.id);
    });
    ([["favorites", "Favorites", "nav.favorites"], ["recent", "Recent", "nav.recent"], ["settings", "Settings", "nav.settings"], ["privacy", "Privacy", "nav.privacy"], ["contact", "Contact", "nav.contact"], ["shortcuts", "Shortcuts", "palette.shortcutsPage"]] as const).forEach(([id, label, key]) => {
      if (match(label) || match(t(key, ctx.locale))) push("navigation", "page", t(key, ctx.locale), t("shell.workspace", ctx.locale), `/${id}/`, undefined, 70, id);
    });
  }
  const ordered = items.sort((a, b) => b.score - a.score).slice(0, ctx.limit ?? 40);
  const labels: Record<string, string> = {
    favorites: t("nav.favorites", ctx.locale), recent: t("nav.recent", ctx.locale), navigation: t("group.navigation", ctx.locale),
    categories: t("nav.categories", ctx.locale), recentFiles: t("group.recentFiles", ctx.locale), tools: t("group.tools", ctx.locale),
  };
  const groups: SearchGroup[] = [];
  for (const id of ["favorites", "recent", "navigation", "categories", "recentFiles", "tools"]) {
    const groupItems = ordered.filter((item) => item.group === id);
    if (groupItems.length) groups.push({ id, label: labels[id] ?? id, items: groupItems });
  }
  return { groups, items: ordered, total: ordered.length };
}

export function search(query: string, ctx: SearchContext): SearchResult {
  if (!state.search) return fallbackSearch(query, ctx);
  try {
    const raw = (state.search as unknown as { searchAll: (q: string, c: SearchContext) => unknown }).searchAll(query, ctx);
    const result = raw as Partial<SearchResult> | Promise<Partial<SearchResult>> | undefined;
    if (result && typeof (result as Promise<Partial<SearchResult>>).then === "function") {
      void (result as Promise<Partial<SearchResult>>).then(() => undefined).catch(() => undefined);
      return fallbackSearch(query, ctx);
    }
    const value = result as Partial<SearchResult> | undefined;
    const items = Array.isArray(value?.items) ? value.items : [];
    const groups = Array.isArray(value?.groups)
      ? value.groups.map((group) => ({
          id: (group as { id?: string; key?: string }).id ?? (group as { key?: string }).key ?? "group",
          label: (group as { label?: string; title?: string }).label ?? (group as { title?: string }).title ?? "Group",
          items: Array.isArray((group as { items?: SearchItem[] }).items) ? (group as { items: SearchItem[] }).items : [],
        }))
      : [];
    return { groups, items, total: value?.total ?? items.length };
  } catch {
    return fallbackSearch(query, ctx);
  }
}
