// @vitest-environment jsdom

import { beforeAll, describe, expect, it, vi } from "vitest";
import { getPreferences, setPreferences, addFavorite, removeFavorite, getFavorites,
  pushRecentTool, getRecentTools, clearRecentTools, addRecentFile, getRecentFiles,
  removeRecentFile, clearRecentFiles, saveProject, getProjects, eraseAllLocalData,
  estimateStorage, readAllLocal } from "../../src/core/storage";
import { t, LOCALE_LABELS, isRTL, normalizeLocale } from "../../src/core/i18n";
import { normalizeText, rankTools, searchAll, MAX_RESULTS } from "../../src/core/search";
import { installGlobalShortcuts, type GlobalShortcutHandlers } from "../../src/core/shortcuts";
import type { CategoryMeta, ToolSpec } from "../../src/core/types";

function tool(id: string, name: string, extras: Partial<ToolSpec> = {}): ToolSpec {
  return {
    id, name, description: `Description for ${name}`, category: "text",
    keywords: [], input: "text", impl: id, preview: "text", exports: ["txt"], ...extras,
  };
}

const CATEGORY: CategoryMeta = {
  id: "text", label: "Text", description: "Words and characters", count: 1,
  index: 5, accent: "#000", tint: "#fff",
};

describe("storage memory fallback", () => {
  beforeAll(() => { vi.stubGlobal("indexedDB", undefined); });

  it("stores preferences, favorites and recent tools", async () => {
    await eraseAllLocalData();
    expect((await getPreferences()).theme).toBe("light");
    await setPreferences({ theme: "dark" });
    expect((await getPreferences()).theme).toBe("dark");
    expect(await addFavorite("json-studio")).toEqual(["json-studio"]);
    expect(await addFavorite("regex-tester")).toEqual(["regex-tester", "json-studio"]);
    expect(await removeFavorite("json-studio")).toEqual(["regex-tester"]);
    expect(await pushRecentTool("word-counter")).toEqual(["word-counter"]);
    expect(await pushRecentTool("json-studio")).toEqual(["json-studio", "word-counter"]);
    expect((await estimateStorage()).records).toBeGreaterThan(0);
    await clearRecentTools();
    expect(await getRecentTools()).toEqual([]);
  });

  it("stores recent file metadata without raw bytes by default", async () => {
    await eraseAllLocalData();
    const file = new File(["hello"], "notes.txt", { type: "text/plain" });
    const record = await addRecentFile(file, "text-cleaner");
    expect(record.name).toBe("notes.txt");
    expect(record.blob).toBeUndefined();
    expect(record.format).toBe("txt");
    expect((await getRecentFiles())).toHaveLength(1);
    await removeRecentFile(record.id);
    expect(await getRecentFiles()).toEqual([]);
    const many = Array.from({ length: 20 }, (_, index) =>
      new File([`x${index}`], `f${index}.txt`, { type: "text/plain" }));
    const added = await addRecentFile(many, "text-cleaner");
    expect(added).toHaveLength(12);
    expect(await getRecentFiles()).toHaveLength(12);
    await clearRecentFiles();
    expect(await getRecentFiles()).toEqual([]);
  });

  it("stores projects and erases everything", async () => {
    await eraseAllLocalData();
    await saveProject({ id: "p1", name: "Draft", toolId: "json-studio", updatedAt: 1 });
    expect(await getProjects()).toHaveLength(1);
    await eraseAllLocalData();
    expect(await getProjects()).toEqual([]);
    expect((await estimateStorage()).records).toBe(0);
  });

  it("erase removes file rows from the files store", async () => {
    await eraseAllLocalData();
    const file = new File(["hello"], "erase.txt", { type: "text/plain" });
    await addRecentFile(file, "text-cleaner");
    expect(await readAllLocal("files")).toHaveLength(1);
    expect(await eraseAllLocalData()).toBe(true);
    expect(await readAllLocal("files")).toEqual([]);
  });

  it("clearRecentTools returns true without IndexedDB", async () => {
    await pushRecentTool("word-counter");
    expect(await clearRecentTools()).toBe(true);
    expect(await getRecentTools()).toEqual([]);
  });
});

describe("i18n", () => {
  it("translates common labels and falls back safely", () => {
    expect(t("action.search", "zh")).toBe("搜索");
    expect(t("action.search", "ja")).toBe("検索");
    expect(t("nav.home", "es")).toBe("Inicio");
    expect(t("action.search", "en")).toBe("Search");
    expect(t("completely.unknownKey", "en")).toBe("Unknown Key");
    expect(t("category.results", "en", { count: 4 })).toBe("4 tools");
  });

  it("exposes locale labels and RTL detection", () => {
    expect(Object.keys(LOCALE_LABELS)).toEqual(["en", "zh", "ja", "es", "fr", "de", "hi", "ar"]);
    expect(isRTL("ar")).toBe(true);
    expect(isRTL("en-US")).toBe(false);
    expect(normalizeLocale("zh-CN")).toBe("zh");
  });
});

describe("search", () => {
  const tools = [
    tool("cafe", "Café Résumé", { featured: true }),
    tool("word-counter", "Word Counter", { keywords: ["words", "count"], popular: true }),
    tool("json-studio", "JSON Studio", { keywords: ["format", "validate"] }),
  ];

  it("normalizes diacritics and ranks by relevance", () => {
    expect(normalizeText("Café Résumé")).toBe("cafe resume");
    expect(rankTools("cafe resume", tools)[0].id).toBe("cafe");
    expect(rankTools("word count", tools)[0].id).toBe("word-counter");
    expect(rankTools("zzzz", tools)).toEqual([]);
  });

  it("returns ordered groups with a 40 item cap", () => {
    const many = Array.from({ length: 60 }, (_, index) => tool(`t${index}`, `Tool ${index}`));
    const result = searchAll("tool", {
      tools: many, categories: [CATEGORY], favorites: ["t1"], recentTools: ["t2"], locale: "en",
    });
    const groupIds = result.groups.map((group) => group.id);
    expect(groupIds).toEqual([
      "favorites", "recent", "navigation", "categories", "recentFiles", "tools",
    ].filter((id) => groupIds.includes(id)));
    expect(result.items.length).toBeLessThanOrEqual(MAX_RESULTS);
    expect(result.total).toBe(result.items.length);
    expect(result.items.some((item) => item.group === "favorites")).toBe(true);
  });
});

describe("shortcuts", () => {
  it("fires global shortcuts and respects typing targets", () => {
    const calls: string[] = [];
    const handlers: GlobalShortcutHandlers = {
      onSearch: () => calls.push("search"),
      onOpen: () => calls.push("open"),
      onPaste: () => calls.push("paste"),
      onShortcuts: () => calls.push("shortcuts"),
      onEscape: () => calls.push("escape"),
      onPhotoTool: (key) => calls.push(`photo:${key}`),
      onDelete: () => calls.push("delete"),
    };
    const cleanup = installGlobalShortcuts(handlers);
    const key = (name: string, init: KeyboardEventInit = {}, target: Element = document.body) => {
      target.dispatchEvent(new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...init }));
    };
    key("k", { metaKey: true });
    key("o", { ctrlKey: true });
    key("v", { metaKey: true });
    key("?", { shiftKey: true });
    key("Escape");
    key("v");
    key("Delete");
    expect(calls).toEqual(["search", "open", "paste", "shortcuts", "escape", "photo:v", "delete"]);

    const input = document.createElement("input");
    document.body.append(input);
    input.focus();
    calls.length = 0;
    key("v", {}, input);
    key("?", { shiftKey: true }, input);
    key("k", { metaKey: true }, input);
    expect(calls).toEqual(["search"]);
    cleanup();
    calls.length = 0;
    key("k", { metaKey: true });
    expect(calls).toEqual([]);
  });

  it("opens the launcher with Control+Option+Space", () => {
    const onSearch = vi.fn();
    const cleanup = installGlobalShortcuts({ onSearch });
    document.body.dispatchEvent(new KeyboardEvent("keydown", {
      key: " ", code: "Space", ctrlKey: true, altKey: true, bubbles: true, cancelable: true,
    }));
    expect(onSearch).toHaveBeenCalledTimes(1);
    cleanup();
  });
});
