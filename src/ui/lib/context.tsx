import { createContext, useContext } from "react";
import type { CategoryId, Preferences, RecentFileRecord } from "../../core/types";
import type { Locale, ParsedLocation } from "../../core/routes";

export interface Handoff {
  files?: File[];
  text?: string;
  source: "drop" | "picker" | "paste" | "recommend";
  at: number;
}

export interface AppContextValue {
  location: ParsedLocation;
  locale: Locale;
  prefs: Preferences;
  effectiveTheme: "light" | "dark";
  favorites: string[];
  recentTools: string[];
  recentFiles: RecentFileRecord[];
  paletteOpen: boolean;
  shortcutsOpen: boolean;
  handoff: Handoff | null;
  navigate: (path: string) => void;
  openTool: (id: string) => void;
  openCategory: (id: CategoryId) => void;
  setPrefs: (patch: Partial<Preferences>) => void;
  toggleFavorite: (id: string) => void;
  setPaletteOpen: (open: boolean) => void;
  setShortcutsOpen: (open: boolean) => void;
  toggleTheme: () => void;
  setHandoff: (handoff: Handoff | null) => void;
  refreshRecentFiles: () => Promise<void>;
  refreshLocalState: () => Promise<void>;
  t: (key: string, vars?: Record<string, string | number>) => string;
}

export const AppContext = createContext<AppContextValue | null>(null);

export function useApp(): AppContextValue {
  const value = useContext(AppContext);
  if (!value) throw new Error("useApp must be used inside the ToolKit app shell");
  return value;
}
