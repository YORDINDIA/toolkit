import { useCallback, useEffect, useRef, useState } from "react";
import type { ReactNode } from "react";
import {
  BookOpen, ChevronDown, Coffee, Heart, Home, Keyboard, Languages, Mail,
  Menu, Moon, PanelLeftClose, PanelLeftOpen, Search, Settings, ShieldCheck,
  Sun, X, Globe2,
} from "lucide-react";
import type { LucideIcon } from "lucide-react";
import { CATEGORY_IDS } from "../../core/types";
import { href as localeHref, LOCALES, navigate as routeNavigate, type Locale } from "../../core/routes";
import { i18n, registry, t as translate } from "../lib/bridge";
import { categoryIcon } from "../lib/categoryMeta";
import { visibleCategories } from "../lib/catalogCounts";
import { useApp } from "../lib/context";
import { searchShortcut } from "../lib/platform";

/** macOS-style title bar that keeps the web build visually native on a Mac. The whole bar is decorative, so screen readers skip it. */
export function MacTitlebar() {
  const { t } = useApp();
  return (
    <div className="mac-titlebar" aria-hidden="true">
      <div className="mac-titlebar__traffic" aria-hidden="true">
        <span className="mac-titlebar__light mac-titlebar__light--close" />
        <span className="mac-titlebar__light mac-titlebar__light--minimize" />
        <span className="mac-titlebar__light mac-titlebar__light--maximize" />
      </div>
      <div className="mac-titlebar__title">
        <span className="mac-titlebar__appmark">t</span>
        <strong>Toolkit Love</strong>
      </div>
      <span className="mac-titlebar__status"><span className="pulse-dot" /> {t("status.local")}</span>
    </div>
  );
}

function usePopover() {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const onDown = (event: PointerEvent) => {
      if (ref.current && !ref.current.contains(event.target as Node)) setOpen(false);
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") { event.stopPropagation(); setOpen(false); }
    };
    document.addEventListener("pointerdown", onDown);
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("pointerdown", onDown);
      document.removeEventListener("keydown", onKey, true);
    };
  }, [open]);
  return { open, setOpen, ref };
}

/* ---------------------------------- rail ---------------------------------- */

export function Rail() {
  const { location, favorites, recentTools, t, navigate, prefs, setPrefs } = useApp();
  const categories = registry().CATEGORY_META;
  const scrollRef = useRef<HTMLDivElement>(null);
  const [fade, setFade] = useState<{ top: boolean; bottom: boolean }>({ top: false, bottom: false });

  const updateFade = useCallback(() => {
    const el = scrollRef.current;
    if (!el) return;
    const top = el.scrollTop > 4;
    const bottom = el.scrollTop + el.clientHeight < el.scrollHeight - 4;
    setFade((prev) => (prev.top === top && prev.bottom === bottom ? prev : { top, bottom }));
  }, []);

  useEffect(() => {
    updateFade();
    const el = scrollRef.current;
    if (!el) return;
    const observer = typeof ResizeObserver !== "undefined" ? new ResizeObserver(updateFade) : null;
    observer?.observe(el);
    window.addEventListener("resize", updateFade);
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", updateFade);
    };
  }, [updateFade, prefs.sidebarCollapsed]);

  const currentCategory = location.route.kind === "category" ? location.route.id : null;
  const activeToolCategory = location.route.kind === "tool"
    ? registry().findTool(location.route.id)?.category ?? null
    : null;

  const isActive = (path: string) => {
    if (path === "/") return location.route.kind === "home";
    if (path === "/favorites") return location.route.kind === "page" && location.route.id === "favorites";
    if (path === "/recent") return location.route.kind === "page" && location.route.id === "recent";
    if (path === "/privacy") return location.route.kind === "page" && location.route.id === "privacy";
    if (path === "/settings") return location.route.kind === "page" && location.route.id === "settings";
    if (path === "/contact") return location.route.kind === "page" && location.route.id === "contact";
    return location.route.kind === "category" && location.route.id === path.slice(1);
  };

  const activeCatIds = visibleCategories(categories).map((category) => category.id);

  const item = (path: string, label: string, Icon: LucideIcon, badge?: number) => (
    <button
      key={path}
      className={`rail-item${isActive(path) ? " is-active" : ""}`}
      onClick={() => navigate(path)}
      aria-current={isActive(path) ? "page" : undefined}
      title={label}
    >
      <Icon />
      <span>{label}</span>
      {badge ? <em className="rail-item__badge">{badge}</em> : null}
    </button>
  );

  const renderCategory = (id: (typeof CATEGORY_IDS)[number]) => {
    const meta = categories.find((category) => category.id === id);
    const Icon = categoryIcon(id);
    const active = currentCategory === id || activeToolCategory === id;
    return (
      <button
        key={id}
        className={`rail-item${active ? " is-active" : ""}`}
        onClick={() => navigate(`/${id}`)}
        aria-current={currentCategory === id ? "page" : undefined}
        title={`${meta?.label ?? id} (${meta?.count ?? 0})`}
      >
        <Icon />
        <span>{meta?.label ?? id}</span>
      </button>
    );
  };

  const scrollClass = [
    "rail__scroll",
    fade.top ? "is-fade-top" : "",
    fade.bottom ? "is-fade-bottom" : "",
  ].filter(Boolean).join(" ");

  return (
    <aside className="rail" aria-label={t("shell.mainNav")}>
      <button className="rail__brand" onClick={() => navigate("/")} aria-label={t("shell.homeLabel")}><span>l</span></button>
      <div className={scrollClass} ref={scrollRef} onScroll={updateFade}>
        <div className="rail__group">
          <p className="rail__label micro">{t("shell.go")}</p>
          {item("/", t("nav.home"), Home)}
          {item("/favorites", t("nav.favorites"), Heart, favorites.length)}
          {item("/recent", t("nav.recent"), BookOpen, recentTools.length)}
        </div>
        <div className="rail__group">
          <p className="rail__label micro">{t("common.tools")}</p>
          {activeCatIds.map(renderCategory)}
        </div>
      </div>
      <div className="rail__footer">
        {item("/privacy", t("nav.privacy"), ShieldCheck)}
        {item("/settings", t("nav.settings"), Settings)}
        <button
          className="rail-item rail-item--collapse"
          onClick={() => setPrefs({ sidebarCollapsed: !prefs.sidebarCollapsed })}
          aria-label={prefs.sidebarCollapsed ? t("shell.expandSidebar") : t("shell.collapseSidebar")}
          aria-pressed={prefs.sidebarCollapsed}
          title={prefs.sidebarCollapsed ? t("shell.expandSidebar") : t("shell.collapseSidebar")}
        >
          {prefs.sidebarCollapsed ? <PanelLeftOpen /> : <PanelLeftClose />}
          <span>{prefs.sidebarCollapsed ? t("shell.expand") : t("shell.collapse")}</span>
        </button>
      </div>
    </aside>
  );
}

/* --------------------------------- top bar -------------------------------- */

export function TopBar({ onOpenDrawer }: { onOpenDrawer: () => void }) {
  const { location, locale, t, navigate, setPaletteOpen, setShortcutsOpen } = useApp();
  const lang = usePopover();
  const local = usePopover();
  const crumbs = breadcrumbs(location);
  return (
    <header className="topbar">
      <button className="icon-btn menu-trigger" onClick={onOpenDrawer} aria-label={t("shell.openNav")}><Menu size={18} /></button>
      <button className="wordmark" dir="ltr" onClick={() => navigate("/")} aria-label={t("shell.homeLabel")}>
        local<i>.</i>kit
      </button>
      <span className="divider-slash" aria-hidden="true">/</span>
      <nav className="breadcrumbs" aria-label={t("shell.breadcrumb")}>
        {crumbs.map((crumb, index) => (
          <span key={`${crumb.label}-${index}`} style={{ display: "inline-flex", alignItems: "center", gap: 9 }}>
            {index > 0 && <span className="divider-slash" aria-hidden="true">/</span>}
            {crumb.path && index < crumbs.length - 1
              ? <button className="crumb-prev" onClick={() => navigate(crumb.path!)}>{crumb.label}</button>
              : <strong>{crumb.label}</strong>}
          </span>
        ))}
      </nav>
      <span className="topbar__spacer" />
      <button className="search-pill" onClick={() => setPaletteOpen(true)} aria-label={`${t("palette.placeholder")} ${searchShortcut()}`}>
        <Search size={16} />
        <span>{t("palette.placeholder")}</span>
        <kbd>{searchShortcut()}</kbd>
      </button>
      <div className="topbar__actions">
        <div className="lang-picker" ref={lang.ref}>
          <button className="icon-btn" onClick={() => lang.setOpen(!lang.open)} aria-label={t("shell.language")} aria-expanded={lang.open} aria-haspopup="menu">
            <Languages size={17} />
          </button>
          {lang.open && (
            <div className="menu-popover" role="menu">
              <p className="menu-popover__title micro">{t("nav.language")}</p>
              <div className="menu-popover__list">
                {LOCALES.map((code) => (
                  <button
                    key={code}
                    className="menu-popover__item"
                    role="menuitemradio"
                    aria-checked={code === locale}
                    onClick={() => { changeLocale(code); lang.setOpen(false); }}
                  >
                    {i18n().LOCALE_LABELS[code] ?? code}
                    <span>{code}</span>
                  </button>
                ))}
              </div>
            </div>
          )}
        </div>
        <div className="local-badge" ref={local.ref}>
          <button className="local-pill" onClick={() => local.setOpen(!local.open)} aria-expanded={local.open} aria-haspopup="dialog">
            <span className="pulse-dot" aria-hidden="true" />
            <span>{t("status.local")}</span>
          </button>
          {local.open && (
            <div className="menu-popover menu-popover--wide" role="dialog" aria-label={t("category.localProcessing")}>
              <p className="menu-popover__title">{t("status.local")} <span className="micro">· {t("p5a.localNoServer")}</span></p>
              <div className="local-card__row"><ShieldCheck size={18} /><span><strong>{t("status.ready")}</strong><small>{t("p5a.localReadsInput")}</small></span></div>
              <div className="local-card__row"><Globe2 size={18} /><span><strong>{t("home.offlineReady")}</strong><small>{t("p5a.localOfflineBody")}</small></span></div>
              <div className="local-card__row"><BookOpen size={18} /><span><strong>{t("p5a.localMetaTitle")}</strong><small>{t("p5a.localMetaBody")}</small></span></div>
              <button className="link btn btn--sm" onClick={() => { local.setOpen(false); navigate("/privacy"); }}>{t("home.privacyLink")} <ChevronDown size={14} /></button>
            </div>
          )}
        </div>
        <KeepAwakeButton />
        <button className="icon-btn" onClick={toggleThemeSafe} aria-label={t("shell.toggleTheme")} title={t("shell.toggleTheme")} data-qa="theme-toggle">
          <ThemeIcon />
        </button>
        <button className="icon-btn topbar__shortcuts" onClick={() => setShortcutsOpen(true)} aria-label={t("shell.shortcuts")} title={t("shell.shortcutsTitle")}><Keyboard size={17} /></button>
      </div>
    </header>
  );
}

type ScreenWakeLock = { release: () => Promise<void>; addEventListener: (type: "release", listener: () => void) => void };
type NativeKeepAwakeBridge = { postMessage: (message: boolean) => void };

function KeepAwakeButton() {
  const [active, setActive] = useState(false);
  const lock = useRef<ScreenWakeLock | null>(null);

  useEffect(() => () => {
    void lock.current?.release();
    const native = (window as Window & { webkit?: { messageHandlers?: { keepAwake?: NativeKeepAwakeBridge } } }).webkit?.messageHandlers?.keepAwake;
    native?.postMessage(false);
  }, []);

  const toggle = async () => {
    const native = (window as Window & { webkit?: { messageHandlers?: { keepAwake?: NativeKeepAwakeBridge } } }).webkit?.messageHandlers?.keepAwake;
    if (native) {
      native.postMessage(!active);
      setActive((value) => !value);
      return;
    }
    if (lock.current) {
      await lock.current.release();
      lock.current = null;
      setActive(false);
      return;
    }
    const wakeLock = (navigator as Navigator & { wakeLock?: { request: (type: "screen") => Promise<ScreenWakeLock> } }).wakeLock;
    if (!wakeLock) return;
    try {
      const next = await wakeLock.request("screen");
      lock.current = next;
      setActive(true);
      next.addEventListener("release", () => {
        lock.current = null;
        setActive(false);
      });
    } catch {
      setActive(false);
    }
  };

  return (
    <button className={`icon-btn${active ? " is-active" : ""}`} onClick={() => void toggle()} aria-pressed={active} aria-label={active ? "Allow display to sleep" : "Keep display awake"} title={active ? "Allow display to sleep" : "Keep display awake"}>
      <Coffee size={17} />
    </button>
  );
}

function ThemeIcon() {
  const { effectiveTheme } = useApp();
  return effectiveTheme === "dark" ? <Sun size={17} /> : <Moon size={17} />;
}

function toggleThemeSafe() {
  window.dispatchEvent(new Event("lk:toggle-theme"));
}

function changeLocale(locale: Locale) {
  const parts = window.location.pathname.split("/").filter(Boolean);
  if (LOCALES.includes(parts[0] as Locale)) parts.shift();
  routeNavigate(`/${parts.join("/")}`, locale);
}

function breadcrumbs(location: ReturnType<typeof useApp>["location"]): Array<{ label: string; path?: string }> {
  const categories = registry().CATEGORY_META;
  const home = { label: translate("nav.home", location.locale), path: "/" };
  if (location.route.kind === "home") return [{ label: home.label }];
  if (location.route.kind === "category") {
    const id = location.route.id;
    return [home, { label: categories.find((item) => item.id === id)?.label ?? id }];
  }
  if (location.route.kind === "tool") {
    const tool = registry().findTool(location.route.id);
    const category = tool && categories.find((item) => item.id === tool.category);
    return [home, { label: category?.label ?? translate("shell.tools", location.locale), path: `/${tool?.category ?? "images"}` }, { label: tool?.name ?? location.route.id }];
  }
  if (location.route.kind === "notfound") return [home, { label: translate("notFound.title", location.locale) }];
  const label = translate(`nav.${location.route.id}`, location.locale);
  return [home, { label: label === location.route.id ? translate("shell.workspace", location.locale) : label }];
}

/* ------------------------------ mobile pieces ------------------------------ */

export function MobileBar({ onOpenDrawer }: { onOpenDrawer: () => void }) {
  const { location, t, navigate, setPaletteOpen } = useApp();
  const items: Array<{ path: string; label: string; icon: LucideIcon; action?: () => void }> = [
    { path: "/", label: t("nav.home"), icon: Home },
    { path: "/favorites", label: t("nav.favorites"), icon: Heart },
    { path: "/recent", label: t("nav.recent"), icon: BookOpen },
    { path: "search", label: t("action.search"), icon: Search, action: () => setPaletteOpen(true) },
    { path: "more", label: t("common.more"), icon: Menu, action: onOpenDrawer },
  ];
  return (
    <nav className="bottom-tabs" aria-label={t("shell.mobileNav")}>
      {items.map(({ path, label, icon: Icon, action }) => {
        const active = location.route.kind === "home" && path === "/"
          || location.route.kind === "page" && path === `/${location.route.id}`;
        return (
          <button key={path} className={`bottom-tabs__item${active ? " is-active" : ""}`} onClick={action ?? (() => navigate(path))} aria-current={active ? "page" : undefined}>
            <Icon /><span>{label}</span>
          </button>
        );
      })}
    </nav>
  );
}

export function Drawer({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { location, favorites, recentTools, t, navigate } = useApp();
  const categories = registry().CATEGORY_META;
  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") onClose(); };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);
  if (!open) return null;
  const go = (path: string) => { navigate(path); onClose(); };
  const item = (path: string, label: string, Icon: LucideIcon, badge?: number) => (
    <button key={path} className={`drawer__item${location.route.kind === "home" && path === "/" || location.route.kind === "page" && path === `/${location.route.id}` ? " is-active" : ""}`} onClick={() => go(path)}>
      <Icon size={17} /><span>{label}</span>{badge ? <small>{badge}</small> : null}
    </button>
  );
  return (
    <>
      <button className="drawer-scrim" onClick={onClose} aria-label={t("shell.closeNav")} />
      <aside className="drawer" aria-label={t("shell.allNav")}>
        <div className="drawer__head">
          <span className="wordmark" dir="ltr">local<i>.</i>kit</span>
          <button className="icon-btn" onClick={onClose} aria-label={t("shell.closeNav")}><X size={17} /></button>
        </div>
        <div className="drawer__scroll">
          <div className="drawer__group">
            {item("/", t("nav.home"), Home)}
            {item("/favorites", t("nav.favorites"), Heart, favorites.length)}
            {item("/recent", t("nav.recent"), BookOpen, recentTools.length)}
          </div>
          <div className="drawer__group">
            <p className="micro" style={{ padding: "4px 10px 8px" }}>{t("nav.categories")}</p>
            {visibleCategories(categories).map((category) => (
              <button key={category.id} className={`drawer__item${location.route.kind === "category" && location.route.id === category.id ? " is-active" : ""}`} onClick={() => go(`/${category.id}`)}>
                <span className="rail-dot" style={{ background: category.accent }} />
                <span>{category.label}</span><small>{category.count}</small>
              </button>
            ))}
          </div>
          <div className="drawer__group">
            {item("/shortcuts", t("nav.shortcuts"), Keyboard)}
            {item("/settings", t("nav.settings"), Settings)}
            {item("/privacy", t("nav.privacy"), ShieldCheck)}
            {item("/contact", t("nav.contact"), Mail)}
          </div>
        </div>
      </aside>
    </>
  );
}

export function BreadcrumbSlash({ children }: { children?: ReactNode }) {
  return <span className="divider-slash" aria-hidden="true">{children ?? "/"}</span>;
}

export { localeHref };
