import { describe, expect, it } from "vitest";
import { parsePath } from "../../src/core/routes";
import { NOT_FOUND_TITLE, pageTitle } from "../../src/ui/lib/pageTitle";

// Expected strings are the <title> values in the static HTML that the build writes to dist/.
const title = (path: string) => {
  const { locale, route } = parsePath(path);
  return pageTitle(route, locale);
};

describe("pageTitle: home", () => {
  it("uses the English home title", () => {
    expect(title("/")).toBe("ToolKit — 546 tools that run in your browser");
  });

  it("adds the locale name for a non-English home", () => {
    expect(title("/zh/")).toBe("ToolKit — 546 tools that run in your browser — 中文");
  });
});

describe("pageTitle: category", () => {
  it("uses the label and count for an English category", () => {
    expect(title("/images/")).toBe("Images tools (99) — ToolKit");
  });

  it("keeps a zero-count category title", () => {
    expect(title("/career/")).toBe("Career tools (0) — ToolKit");
  });

  it("adds the locale name for a non-English category", () => {
    expect(title("/ja/images/")).toBe("Images tools (99) — ToolKit — 日本語");
  });
});

describe("pageTitle: tool", () => {
  it("uses the tool name, category label, and site name", () => {
    expect(title("/tools/word-counter/")).toBe("Word Counter — Text tool | ToolKit");
  });

  it("uses the category of the primary tool entry", () => {
    expect(title("/tools/photo-editor/")).toBe("Photo Editor — Images tool | ToolKit");
  });

  it("adds the locale name for a non-English tool", () => {
    expect(title("/zh/tools/word-counter/")).toBe("Word Counter — Text tool | ToolKit — 中文");
  });
});

describe("pageTitle: info pages", () => {
  it("uses the English page title", () => {
    expect(title("/settings/")).toBe("Settings — ToolKit");
    expect(title("/recent/")).toBe("Recent files — ToolKit");
  });

  it("uses the keyboard shortcuts title with a locale name", () => {
    expect(title("/zh/shortcuts/")).toBe("Keyboard shortcuts — ToolKit — 中文");
  });

  it("adds the Arabic locale name to the privacy title", () => {
    expect(title("/ar/privacy/")).toBe("Privacy — ToolKit — العربية");
  });
});

describe("pageTitle: not found", () => {
  it("uses the not-found title for an unknown path", () => {
    expect(title("/this-route-does-not-exist/")).toBe("Page not found — ToolKit");
    expect(NOT_FOUND_TITLE).toBe("Page not found — ToolKit");
  });

  it("uses the same not-found title with no locale suffix", () => {
    expect(title("/ja/tools/does-not-exist/")).toBe("Page not found — ToolKit");
    expect(title("/zh/unknown/")).toBe("Page not found — ToolKit");
  });

  it("uses the not-found title for an unknown tool slug", () => {
    expect(title("/tools/does-not-exist/")).toBe("Page not found — ToolKit");
  });
});
