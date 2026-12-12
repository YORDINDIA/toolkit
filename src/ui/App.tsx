import { guideMarkup } from "../core/tool-guides.mjs";
import { Component, useCallback, useEffect, useMemo, useLayoutEffect, useRef, useState, type ErrorInfo, type ReactNode } from "react";
import { RotateCcw, UploadCloud, X } from "lucide-react";
import { DEFAULT_PREFERENCES, type CategoryId, type Preferences, type RecentFileRecord, type ToolSpec } from "../core/types";
import { parsePath, navigate as routeNavigate, type Locale, type ParsedLocation } from "../core/routes";
import { isRTL } from "../core/i18n";
import { getRegisteredSurface, installShortcuts, isToolSurfaceReady, loadToolSurface, registry, storage, t as translate } from "./lib/bridge";
import { AppContext, type Handoff } from "./lib/context";
import { collectDroppedFiles } from "./lib/recommend";
import { pageTitle } from "./lib/pageTitle";
import { MacTitlebar, Rail, TopBar, MobileBar, Drawer } from "./components/Shell";
import { CommandPalette } from "./components/CommandPalette";
import { readClipboard } from "./components/UniversalDrop";
import { Home } from "./pages/Home";
import { CategoryPage } from "./pages/Category";
import { ToolWorkspace } from "./pages/ToolWorkspace";
import { ContactPage, PrivacyPage, SavedPage, SettingsPage, ShortcutsDialog, ShortcutsPage } from "./pages/InfoPages";
import { NotFound } from "./pages/NotFound";

/** Input kinds that open a file chooser. Other kinds focus the text box instead. */
const FILE_INPUTS: readonly string[] = ["file", "files", "folder", "camera", "microphone", "screen", "mixed"];

class RouteErrorBoundary extends Component<
  { children: ReactNode; onGoHome: () => void; locale: Locale },
  { error: Error | null }
> {
  state: { error: Error | null } = { error: null };

  static getDerivedStateFromError(error: Error) {
    return { error };
  }

  componentDidCatch(error: Error, info: ErrorInfo) {
    console.error("Route render error:", error, info.componentStack);
  }

  render() {
    if (this.state.error) {
      return (
        <section className="simple-hero">
          <div className="card error-boundary">
            <p className="eyebrow micro">{translate("app.errorEyebrow", this.props.locale)}</p>
            <h1>{translate("app.errorTitle", this.props.locale)}</h1>
            <p className="lede">{this.state.error.message || translate("app.errorFallback", this.props.locale)}</p>
            <div className="simple-hero__actions">
              <button className="btn btn--primary" onClick={() => this.setState({ error: null })}>
                <RotateCcw size={15} /> {translate("action.tryAgain", this.props.locale)}
              </button>
              <button className="btn btn--quiet" onClick={() => { this.setState({ error: null }); this.props.onGoHome(); }}>
                {translate("notFound.home", this.props.locale)}
              </button>
            </div>
          </div>
        </section>
      );
    }
    return this.props.children;
  }
}

export default function App() {
  const [location, setLocation] = useState<ParsedLocation>(() => parsePath(window.location.pathname));
  const [prefsReady, setPrefsReady] = useState(false);
  const [prefs, setPrefsState] = useState<Preferences>(DEFAULT_PREFERENCES);
  const [favorites, setFavorites] = useState<string[]>([]);
  const [recentTools, setRecentTools] = useState<string[]>([]);
  const [recentFiles, setRecentFiles] = useState<RecentFileRecord[]>([]);
  const [handoff, setHandoff] = useState<Handoff | null>(null);
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [shortcutsOpen, setShortcutsOpen] = useState(false);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const routeRef = useRef(location.route);
  routeRef.current = location.route;
  const [systemDark, setSystemDark] = useState(() => window.matchMedia("(prefers-color-scheme: dark)").matches);

  const locale = location.locale;
  const route = location.route;
  // Resolve canonical slugs only. Start the active surface alongside local preferences.
  const routeSpec = route.kind === "tool" ? registry().TOOLS.find((tool) => tool.id === route.id) : undefined;
  const routeImpl = routeSpec?.impl;
  useEffect(() => {
    if (routeImpl) void loadToolSurface(routeImpl);
  }, [routeImpl]);
  const routeKind = route.kind;
  const routeId = "id" in location.route ? location.route.id : undefined;
  // The visible guide is outside the React root: do not remove it during core startup.
  // SPA navigation must still replace or clear it before the next paint.
  useLayoutEffect(() => {
    const host = document.getElementById("tool-guide");
    if (!host) return;
    const markup = guideMarkup(locale, routeKind, routeId, import.meta.env.BASE_URL);
    if (host.innerHTML !== markup) host.innerHTML = markup;
  }, [locale, routeKind, routeId]);
  const effectiveTheme: "light" | "dark" = prefs.theme === "system" ? (systemDark ? "dark" : "light") : prefs.theme;

  useEffect(() => {
    const onPop = () => setLocation(parsePath(window.location.pathname));
    window.addEventListener("popstate", onPop);
    return () => window.removeEventListener("popstate", onPop);
  }, []);

  useEffect(() => {
    let live = true;
    let settled = false;
    // Boot must never wait forever on a storage promise that never settles.
    // After the timeout the app boots with defaults; stored data is untouched
    // and later loads retry the same reads.
    const timer = window.setTimeout(() => {
      if (live && !settled) {
        settled = true;
        setPrefsReady(true);
      }
    }, 4000);
    void Promise.allSettled([storage.prefs(), storage.favorites(), storage.recentTools(), storage.recentFiles()]).then((results) => {
      if (!live || settled) return;
      settled = true;
      window.clearTimeout(timer);
      const pick = <T,>(result: PromiseSettledResult<T>, fallback: T): T => (result.status === "fulfilled" ? result.value : fallback);
      setPrefsState({ ...DEFAULT_PREFERENCES, ...pick(results[0], DEFAULT_PREFERENCES) });
      setFavorites(pick(results[1], []));
      setRecentTools(pick(results[2], []).slice(0, 12));
      setRecentFiles(pick(results[3], []));
      setPrefsReady(true);
    });
    return () => { live = false; window.clearTimeout(timer); };
  }, []);

  useEffect(() => {
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const onChange = (event: MediaQueryListEvent) => setSystemDark(event.matches);
    media.addEventListener("change", onChange);
    return () => media.removeEventListener("change", onChange);
  }, []);

  useEffect(() => {
    const media = window.matchMedia("(prefers-reduced-motion: reduce)");
    const onChange = (event: MediaQueryListEvent) => {
      document.documentElement.dataset.reducedMotion = String(event.matches);
    };
    media.addEventListener("change", onChange);
    return () => media.removeEventListener("change", onChange);
  }, []);

  useEffect(() => {
    const root = document.documentElement;
    root.dataset.theme = effectiveTheme;
    root.classList.toggle("dark", effectiveTheme === "dark");
    root.dataset.reducedMotion = String(window.matchMedia("(prefers-reduced-motion: reduce)").matches);
    root.lang = locale === "zh" ? "zh-CN" : locale;
    root.dir = isRTL(locale) ? "rtl" : "ltr";
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", effectiveTheme === "dark" ? "#0a0a0a" : "#ffffff");
  }, [effectiveTheme, locale]);

  // The document title follows the route and locale, including the not-found view.
  const documentTitle = pageTitle(location.route, locale);
  useEffect(() => {
    document.title = documentTitle;
  }, [documentTitle]);

  const setPrefs = useCallback((patch: Partial<Preferences>) => {
    void storage.setPrefs(patch).then((saved) => {
      setPrefsState((current) => ({ ...DEFAULT_PREFERENCES, ...current, ...patch, ...(saved ?? {}) }));
    });
  }, []);

  const toggleTheme = useCallback(() => {
    setPrefs({ theme: effectiveTheme === "dark" ? "light" : "dark" });
  }, [effectiveTheme, setPrefs]);

  const refreshRecentFiles = useCallback(async () => {
    setRecentFiles(await storage.recentFiles());
  }, []);

  // Reload every list that erase or clear can change: preferences, favorites, recent tools, recent files.
  const refreshLocalState = useCallback(async () => {
    const [loadedPrefs, favs, recent, files] = await Promise.all([
      storage.prefs(), storage.favorites(), storage.recentTools(), storage.recentFiles(),
    ]);
    setPrefsState({ ...DEFAULT_PREFERENCES, ...loadedPrefs });
    setFavorites(favs);
    setRecentTools(recent.slice(0, 12));
    setRecentFiles(files);
  }, []);

  const toggleFavorite = useCallback((id: string) => {
    const removing = favorites.includes(id);
    void (removing ? storage.removeFavorite(id) : storage.addFavorite(id)).then((ids) => {
      if (ids) setFavorites(ids);
      else setFavorites((current) => (removing ? current.filter((entry) => entry !== id) : [id, ...current]));
    });
  }, [favorites]);

  const navigate = useCallback((path: string) => {
    setDrawerOpen(false);
    setPaletteOpen(false);
    routeNavigate(path, locale);
  }, [locale]);

  const openTool = useCallback((id: string) => {
    setRecentTools((current) => [id, ...current.filter((entry) => entry !== id)].slice(0, 12));
    void storage.pushRecentTool(id);
    navigate(`/tools/${id}`);
  }, [navigate]);

  const openCategory = useCallback((id: CategoryId) => navigate(`/${id}`), [navigate]);

  useEffect(() => {
    if (!notice) return undefined;
    const timer = window.setTimeout(() => setNotice(null), 6000);
    return () => window.clearTimeout(timer);
  }, [notice]);

  // Read the clipboard once for the shell and hand the result to the active page.
  const pasteIntoShell = useCallback(async () => {
    const result = await readClipboard();
    const at = Date.now();
    if (result.kind === "files") {
      setNotice(null);
      setHandoff({ files: result.files, source: "paste", at });
      return;
    }
    if (result.kind === "text") {
      setNotice(null);
      setHandoff({ text: result.text, source: "paste", at });
      return;
    }
    setNotice(translate(result.kind === "blocked" ? "drop.clipboardBlocked" : "drop.clipboardEmpty", locale));
  }, [locale]);

  // One paste path. The shell reads the clipboard once and shares the result as a handoff.
  // The drop card on home shows that handoff. Tool pages consume it.
  const handlePasteShortcut = useCallback(() => {
    void pasteIntoShell();
  }, [pasteIntoShell]);

  // Ctrl+O or Cmd+O: open the file chooser of the active tool, or the drop card's chooser on home.
  const openFromShortcut = useCallback(() => {
    const route = routeRef.current;
    if (route.kind === "tool") {
      const spec = registry().findTool(route.id);
      if (spec && FILE_INPUTS.includes(spec.input)) {
        document.querySelector<HTMLInputElement>('[data-qa="tool-file-input"]')?.click();
      } else {
        document.querySelector<HTMLTextAreaElement>(".tool-textarea")?.focus();
      }
      return;
    }
    if (route.kind === "home") {
      document.querySelector<HTMLInputElement>('[data-qa="universal-drop"] input[type="file"]:not([webkitdirectory])')?.click();
    }
  }, []);

  useEffect(() => {
    const onToggle = () => toggleTheme();
    const onOpenSearch = () => setPaletteOpen(true);
    window.addEventListener("lk:toggle-theme", onToggle);
    window.addEventListener("lk:open-search", onOpenSearch);
    window.addEventListener("lk:paste", handlePasteShortcut);
    return () => {
      window.removeEventListener("lk:toggle-theme", onToggle);
      window.removeEventListener("lk:open-search", onOpenSearch);
      window.removeEventListener("lk:paste", handlePasteShortcut);
    };
  }, [toggleTheme, handlePasteShortcut]);

  useEffect(() => installShortcuts({
    onSearch: () => setPaletteOpen((open) => !open),
    onFocusSearch: () => setPaletteOpen(true),
    onOpen: openFromShortcut,
    onPaste: handlePasteShortcut,
    onShortcuts: () => setShortcutsOpen((open) => !open),
    onHome: () => navigate("/"),
    onEscape: () => { setPaletteOpen(false); setShortcutsOpen(false); setDrawerOpen(false); },
    onClose: () => { setPaletteOpen(false); setShortcutsOpen(false); setDrawerOpen(false); },
    onToggleTheme: toggleTheme,
    onRun: () => window.dispatchEvent(new Event("lk:run-tool")),
    onExport: () => document.querySelector<HTMLButtonElement>(".export-menu button")?.click(),
  }), [navigate, toggleTheme, openFromShortcut, handlePasteShortcut]);

  useEffect(() => {
    const onDragOver = (event: DragEvent) => {
      if (!event.dataTransfer?.types.includes("Files")) return;
      event.preventDefault();
      setDragging(true);
    };
    const onDragLeave = (event: DragEvent) => {
      if (event.relatedTarget === null) setDragging(false);
    };
    const onDrop = async (event: DragEvent) => {
      setDragging(false);
      // A tool-specific drop target owns its event after calling
      // preventDefault. Do not also route that file to the shell handoff.
      if (event.defaultPrevented) return;
      event.preventDefault();
      const incoming = await collectDroppedFiles(event as unknown as import("react").DragEvent);
      if (!incoming.length) return;
      const first = incoming[0];
      const textLike = /\.(txt|md|csv|tsv|json|jsonl|ya?ml|js|jsx|ts|tsx|py|css|html|xml|log)$/i.test(first.name) || first.type.startsWith("text/");
      let content = "";
      if (textLike && incoming.length === 1) {
        try { content = await first.text(); } catch { content = ""; }
      }
      setHandoff({ files: incoming, text: content || undefined, source: "drop", at: Date.now() });
      void storage.addRecentFile(incoming.slice(0, 8), "home").then(() => { void refreshRecentFiles(); });
      if (location.route.kind !== "tool") navigate("/");
    };
    window.addEventListener("dragover", onDragOver);
    window.addEventListener("dragleave", onDragLeave);
    window.addEventListener("drop", onDrop);
    return () => {
      window.removeEventListener("dragover", onDragOver);
      window.removeEventListener("dragleave", onDragLeave);
      window.removeEventListener("drop", onDrop);
    };
  }, [location.route.kind, navigate, refreshRecentFiles]);

  const t = useCallback((key: string, vars?: Record<string, string | number>) => translate(key, locale, vars), [locale]);
  const context = useMemo(() => ({
    location, locale, prefs, effectiveTheme, favorites, recentTools, recentFiles,
    paletteOpen, shortcutsOpen, handoff, navigate, openTool, openCategory, setPrefs,
    toggleFavorite, setPaletteOpen, setShortcutsOpen, toggleTheme, setHandoff,
    refreshRecentFiles, refreshLocalState, t,
  }), [location, locale, prefs, effectiveTheme, favorites, recentTools, recentFiles,
    paletteOpen, shortcutsOpen, handoff, navigate, openTool, openCategory, setPrefs,
    toggleFavorite, toggleTheme, refreshRecentFiles, refreshLocalState, t]);

  const content = renderRoute(location, routeSpec);
  const routeKey = `${location.locale}:${location.route.kind}:${"id" in location.route ? location.route.id : "home"}`;

  // Overlays render once, outside the boot branch, so search and shortcuts
  // work during boot and never remount (which would drop palette state).
  return (
    <AppContext.Provider value={context}>
      {prefsReady ? (
      <div className="native-window-host mx-auto flex min-h-dvh w-full max-w-[1680px] flex-col border-border bg-background md:my-3 md:min-h-[calc(100dvh-24px)] md:overflow-clip md:rounded-2xl md:border md:shadow-xl">
        <MacTitlebar />
        <div className={`flex flex-1 items-start${prefs.sidebarCollapsed ? " is-rail-collapsed" : ""}`} dir={isRTL(locale) ? "rtl" : undefined} data-qa="app-shell">
          <Rail />
          <main className="min-w-0 flex-1" id="main">
            <TopBar onOpenDrawer={() => setDrawerOpen(true)} />
            <div className="mx-auto w-full max-w-[1240px] px-4 pb-28 pt-2 md:pb-20 lg:px-6" data-qa="content">
              <RouteErrorBoundary key={routeKey} onGoHome={() => navigate("/")} locale={locale}>
                {content}
              </RouteErrorBoundary>
            </div>
          </main>
          <MobileBar onOpenDrawer={() => setDrawerOpen(true)} />
          <Drawer open={drawerOpen} onClose={() => setDrawerOpen(false)} />
          {notice && (
            <div className="fixed bottom-[calc(86px+env(safe-area-inset-bottom,0px))] end-4 z-[80] flex max-w-[min(420px,calc(100vw-32px))] items-center gap-2.5 rounded-lg border border-border bg-card p-2 ps-3.5 text-[13px] leading-relaxed text-foreground shadow-lg md:bottom-4" role="status" data-qa="shell-toast">
              <span>{notice}</span>
              <button className="icon-btn" onClick={() => setNotice(null)} aria-label={translate("action.close", locale)}><X size={14} /></button>
            </div>
          )}
          {dragging && (
            <div className="global-drop" aria-hidden="true">
              <div className="global-drop__inner card"><UploadCloud size={34} /><strong>{t("app.dropTitle")}</strong><span>{t("app.dropBody")}</span></div>
            </div>
          )}
        </div>
      </div>
      ) : (
        <div className="app-boot" role="status">
          <span className="pulse-dot" />
          <span>{t("app.opening")}</span>
        </div>
      )}
      {paletteOpen && <CommandPalette />}
      {shortcutsOpen && <ShortcutsDialog />}
    </AppContext.Provider>
  );
}

function ToolRoute({ spec, locale }: { spec: ToolSpec; locale: Locale }) {
  const [surfaceReady, setSurfaceReady] = useState(() => isToolSurfaceReady(spec.impl));
  const [, setSurfaceTick] = useState(0);
  useEffect(() => {
    let active = true;
    let poll: number | undefined;
    let stopPoll: number | undefined;
    // A surface import that never settles must not block the tool forever.
    // The timeout falls back to the generic workspace. If the chunk still
    // arrives later, it registers in the background; polling then swaps the
    // custom surface in without a reload.
    const timer = window.setTimeout(() => {
      if (!active) return;
      setSurfaceReady(true);
      stopPoll = window.setTimeout(() => { if (poll !== undefined) window.clearInterval(poll); }, 30000);
      poll = window.setInterval(() => {
        if (active && getRegisteredSurface(spec.impl)) {
          if (poll !== undefined) window.clearInterval(poll);
          window.clearTimeout(stopPoll);
          setSurfaceTick((tick) => tick + 1);
        }
      }, 500);
    }, 5000);
    void loadToolSurface(spec.impl)
      .then(() => { if (active) setSurfaceReady(true); })
      .catch(() => { if (active) setSurfaceReady(true); })
      .finally(() => window.clearTimeout(timer));
    return () => {
      active = false;
      window.clearTimeout(timer);
      window.clearTimeout(stopPoll);
      if (poll !== undefined) window.clearInterval(poll);
    };
  }, [spec.impl]);
  if (!surfaceReady) {
    return <div className="flex min-h-40 items-center justify-center gap-2.5 text-sm text-muted-foreground" role="status"><span className="pulse-dot" /><span>{translate("app.opening", locale)}</span></div>;
  }
  return <ToolWorkspace spec={spec} />;
}

function renderRoute(location: ParsedLocation, spec?: ToolSpec) {
  const route = location.route;
  if (route.kind === "notfound") return <NotFound />;
  if (route.kind === "home") return <Home />;
  if (route.kind === "category") return <CategoryPage id={route.id} />;
  if (route.kind === "tool") {
    if (!spec) return <NotFound />;
    return <ToolRoute key={spec.id} spec={spec} locale={location.locale} />;
  }
  if (route.kind === "page") {
    switch (route.id) {
      case "favorites": return <SavedPage kind="favorites" />;
      case "recent": return <SavedPage kind="recent" />;
      case "settings": return <SettingsPage />;
      case "privacy": return <PrivacyPage />;
      case "contact": return <ContactPage />;
      case "shortcuts": return <ShortcutsPage />;
    }
  }
  return <Home />;
}
