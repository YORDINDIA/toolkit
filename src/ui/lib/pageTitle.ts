import { CATEGORY_META, TOOLS, findTool } from "../../core/registry";
import { LOCALE_LABELS } from "../../core/i18n";
import type { Locale, Route } from "../../core/routes";

type PageId = Extract<Route, { kind: "page" }>["id"];

// English titles for the static pages.
const PAGE_TITLES: Record<PageId, string> = {
  recent: "Recent files",
  favorites: "Favorites",
  settings: "Settings",
  privacy: "Privacy",
  contact: "Contact",
  shortcuts: "Keyboard shortcuts",
};

/** Title for unknown routes and unknown tool slugs. It is the same in every locale. */
export const NOT_FOUND_TITLE = "Page not found — ToolKit";

function baseTitle(route: Route): string | null {
  switch (route.kind) {
    case "home":
      return `ToolKit — ${TOOLS.length} tools that run in your browser`;
    case "category": {
      const meta = CATEGORY_META.find((entry) => entry.id === route.id);
      return meta ? `${meta.label} tools (${meta.count}) — ToolKit` : null;
    }
    case "tool": {
      const tool = findTool(route.id);
      if (!tool) return null;
      const category = CATEGORY_META.find((entry) => entry.id === tool.category)?.label ?? "Tools";
      return `${tool.name} — ${category} tool | ToolKit`;
    }
    case "page":
      return `${PAGE_TITLES[route.id]} — ToolKit`;
    case "notfound":
      return null;
  }
}

/**
 * Document title for a route in a locale. Titles stay English.
 * A non-English locale adds its name after the title.
 */
export function pageTitle(route: Route, locale: Locale): string {
  const base = baseTitle(route);
  if (base === null) return NOT_FOUND_TITLE;
  return locale === "en" ? base : `${base} — ${LOCALE_LABELS[locale]}`;
}
