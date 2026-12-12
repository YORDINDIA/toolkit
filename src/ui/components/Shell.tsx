import { useEffect, useRef, useState } from "react";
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
import { cn } from "../../lib/utils";

/** macOS-style title bar that keeps the web build visually native on a Mac. The whole bar is decorative, so screen readers skip it. */
export function MacTitlebar() {
  const { t } = useApp();
  return (
    <div className="grid h-11 grid-cols-[1fr_auto_1fr] items-center border-b border-border bg-card/90 px-3.5 text-[13px] text-muted-foreground backdrop-blur max-[620.98px]:h-[38px]" aria-hidden="true">
      <div className="flex items-center gap-2" aria-hidden="true">
        <span className="size-3 rounded-full bg-[#ff5f57] shadow-[inset_0_0_0_1px_rgba(0,0,0,.14)] max-[620.98px]:size-2.5" />
        <span className="size-3 rounded-full bg-[#febc2e] shadow-[inset_0_0_0_1px_rgba(0,0,0,.14)] max-[620.98px]:size-2.5" />
        <span className="size-3 rounded-full bg-[#28c840] shadow-[inset_0_0_0_1px_rgba(0,0,0,.14)] max-[620.98px]:size-2.5" />
      </div>
      <div className="flex items-center gap-[7px] text-[13px] tracking-[-0.01em] text-foreground">
        <span className="grid size-5 place-items-center rounded-md bg-foreground font-semibold text-background">T</span>
        <strong>ToolKit</strong>
      </div>
      <span className="inline-flex items-center justify-self-end gap-[7px] text-[11px] max-[620.98px]:hidden"><span className="pulse-dot" /> {t("status.local")}</span>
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

const iconBtnClass =
  "inline-grid size-10 shrink-0 place-items-center rounded-md border border-border bg-card text-muted-foreground shadow-sm transition-colors hover:bg-secondary hover:text-foreground";

const popoverClass =
  "absolute end-0 top-[calc(100%+10px)] z-[60] min-w-[220px] rounded-lg border border-border bg-popover p-3 text-popover-foreground shadow-md";

const popoverItemClass = (active?: boolean) =>
  cn(
    "flex w-full items-center gap-2.5 rounded-md px-2.5 py-2 text-start text-[13px] text-muted-foreground hover:bg-secondary hover:text-foreground",
    active && "bg-primary/15 font-semibold text-accent-ink hover:text-accent-ink",
  );

/* --------------------------------- sidebar --------------------------------- */

export function Rail() {
  const { location, favorites, recentTools, t, navigate, prefs, setPrefs } = useApp();
  const categories = registry().CATEGORY_META;
  const collapsed = prefs.sidebarCollapsed;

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

  const itemClass = (active: boolean) =>
    cn(
      "rail-item flex w-full items-center gap-2.5 rounded-md px-2.5 py-2 text-sm text-sidebar-foreground/80 transition-colors hover:bg-sidebar-accent hover:text-sidebar-accent-foreground",
      active && "bg-sidebar-accent font-medium text-sidebar-accent-foreground",
      collapsed && "justify-center px-0",
    );

  const item = (path: string, label: string, Icon: LucideIcon, badge?: number) => (
    <button
      key={path}
      className={itemClass(isActive(path))}
      onClick={() => navigate(path)}
      aria-current={isActive(path) ? "page" : undefined}
      title={label}
    >
      <Icon className="size-4 shrink-0" />
      {!collapsed && <span className="truncate">{label}</span>}
      {!collapsed && badge ? <em className="ms-auto font-mono text-[11px] not-italic text-muted-foreground tnum">{badge}</em> : null}
    </button>
  );

  const renderCategory = (id: (typeof CATEGORY_IDS)[number]) => {
    const meta = categories.find((category) => category.id === id);
    const Icon = categoryIcon(id);
    const active = currentCategory === id || activeToolCategory === id;
    return (
      <button
        key={id}
        className={itemClass(active)}
        onClick={() => navigate(`/${id}`)}
        aria-current={currentCategory === id ? "page" : undefined}
        title={`${meta?.label ?? id} (${meta?.count ?? 0})`}
      >
        <Icon className="size-4 shrink-0" />
        {!collapsed && <span className="truncate">{meta?.label ?? id}</span>}
        {!collapsed && meta ? <em className="ms-auto font-mono text-[11px] not-italic text-muted-foreground tnum">{meta.count}</em> : null}
      </button>
    );
  };

  return (
    <aside
      className={cn(
        "rail sticky top-0 flex h-dvh shrink-0 flex-col self-start border-e border-sidebar-border bg-sidebar text-sidebar-foreground max-[900.98px]:hidden",
        collapsed ? "w-16 px-2 py-3" : "w-[260px] px-3 py-3",
      )}
      aria-label={t("shell.mainNav")}
    >
      <button
        className={cn("rail__brand mb-3 flex items-center gap-2.5 rounded-md px-1.5 py-1.5 text-start hover:bg-sidebar-accent", collapsed && "justify-center px-0")}
        onClick={() => navigate("/")}
      >
        <span className="grid size-8 shrink-0 place-items-center rounded-md bg-primary text-sm font-bold text-primary-foreground">T</span>
        {!collapsed && (
          <span className="min-w-0 leading-tight">
            <span className="block truncate text-[15px] font-semibold tracking-tight" dir="ltr">ToolKit</span>
            <span className="block truncate font-mono text-[11px] text-muted-foreground" dir="ltr">toolkit.love</span>
          </span>
        )}
      </button>
      <div className="min-h-0 flex-1 space-y-5 overflow-y-auto pb-2">
        <div className="space-y-1">
          {!collapsed && <p className="px-2.5 pb-1 text-xs font-medium text-muted-foreground">{t("shell.go")}</p>}
          {item("/", t("nav.home"), Home)}
          {item("/favorites", t("nav.favorites"), Heart, favorites.length)}
          {item("/recent", t("nav.recent"), BookOpen, recentTools.length)}
        </div>
        <div className="space-y-1">
          {!collapsed && <p className="px-2.5 pb-1 text-xs font-medium text-muted-foreground">{t("common.tools")}</p>}
          {activeCatIds.map(renderCategory)}
        </div>
      </div>
      <div className="space-y-1 border-t border-sidebar-border pt-3">
        {item("/privacy", t("nav.privacy"), ShieldCheck)}
        {item("/settings", t("nav.settings"), Settings)}
        <button
          className={itemClass(false)}
          onClick={() => setPrefs({ sidebarCollapsed: !collapsed })}
          aria-label={collapsed ? t("shell.expandSidebar") : t("shell.collapseSidebar")}
          aria-pressed={collapsed}
          title={collapsed ? t("shell.expandSidebar") : t("shell.collapseSidebar")}
        >
          {collapsed ? <PanelLeftOpen className="size-4 shrink-0" /> : <PanelLeftClose className="size-4 shrink-0" />}
          {!collapsed && <span>{t("shell.collapse")}</span>}
        </button>
      </div>
    </aside>
  );
}

/* --------------------------------- top bar --------------------------------- */

export function TopBar({ onOpenDrawer }: { onOpenDrawer: () => void }) {
  const { location, locale, t, navigate, setPaletteOpen, setShortcutsOpen, setPrefs } = useApp();
  const lang = usePopover();
  const local = usePopover();
  const crumbs = breadcrumbs(location);
  return (
    <header className="sticky top-0 z-20 flex h-14 items-center gap-3 border-b border-border bg-background/85 px-4 backdrop-blur max-[720.98px]:gap-2">
      <button className={cn(iconBtnClass, "menu-trigger hidden max-[720.98px]:inline-grid")} onClick={onOpenDrawer} aria-label={t("shell.openNav")}><Menu size={18} /></button>
      <button className="inline-flex shrink-0 items-baseline gap-0.5 text-[19px] font-semibold tracking-tight min-[721px]:hidden" dir="ltr" onClick={() => navigate("/")} aria-label={t("shell.homeLabel")}>
        Tool<em className="not-italic text-accent-ink">Kit</em>
      </button>
      <nav className="breadcrumbs flex min-w-0 items-center gap-2 overflow-hidden whitespace-nowrap text-sm text-muted-foreground max-[620.98px]:hidden" aria-label={t("shell.breadcrumb")}>
        {crumbs.map((crumb, index) => (
          <span key={`${crumb.label}-${index}`} className="inline-flex items-center gap-2">
            {index > 0 && <span className="text-muted-foreground/60" aria-hidden="true">/</span>}
            {crumb.path && index < crumbs.length - 1
              ? <button className="hover:text-foreground max-[720.98px]:hidden" onClick={() => navigate(crumb.path!)}>{crumb.label}</button>
              : <strong className="truncate font-semibold text-foreground">{crumb.label}</strong>}
          </span>
        ))}
      </nav>
      <span className="flex-1" />
      <button
        className="search-pill flex h-9 w-[min(420px,40vw)] min-w-[180px] items-center gap-2 rounded-md border border-border bg-card px-3 text-start text-[13px] text-muted-foreground shadow-sm transition-colors hover:border-field-line hover:text-foreground max-[900.98px]:w-auto max-[900.98px]:min-w-0 max-[720.98px]:size-10 max-[720.98px]:justify-center max-[720.98px]:rounded-full max-[720.98px]:px-0"
        onClick={() => setPaletteOpen(true)}
        // Keep the accessible name aligned with the visible label. The
        // keyboard hint is supplementary content and must not change the
        // button name for label-content-name checks.
        aria-label={t("palette.placeholder")}
      >
        <Search size={16} className="shrink-0" />
        <span className="flex-1 truncate max-[900.98px]:hidden">{t("palette.placeholder")}</span>
        <kbd className="max-[900.98px]:hidden">{searchShortcut()}</kbd>
      </button>
      <div className="flex shrink-0 items-center gap-2 max-[720.98px]:gap-1.5">
        <div className="lang-picker relative" ref={lang.ref}>
          <button className={iconBtnClass} onClick={() => lang.setOpen(!lang.open)} aria-label={t("shell.language")} aria-expanded={lang.open} aria-haspopup="menu">
            <Languages size={17} />
          </button>
          {lang.open && (
            <div className={popoverClass} role="menu">
              <p className="micro mb-2">{t("nav.language")}</p>
              <div className="grid gap-0.5">
                {LOCALES.map((code) => (
                  <button
                    key={code}
                    className={popoverItemClass(code === locale)}
                    role="menuitemradio"
                    aria-checked={code === locale}
                    onClick={() => { setPrefs({ locale: code }); changeLocale(code); lang.setOpen(false); }}
                  >
                    {i18n().LOCALE_LABELS[code] ?? code}
                    <span className="ms-auto font-mono text-[11px] text-muted-foreground">{code}</span>
                  </button>
                ))}
              </div>
            </div>
          )}
        </div>
        <div className="relative" ref={local.ref}>
          <button
            className="inline-flex h-10 items-center gap-[7px] rounded-md border border-border bg-card px-3 text-[13px] font-medium text-muted-foreground shadow-sm transition-colors hover:border-field-line hover:text-foreground max-[720.98px]:px-2.5"
            onClick={() => local.setOpen(!local.open)}
            aria-label={t("status.local")}
            aria-expanded={local.open}
            aria-haspopup="dialog"
          >
            <span className="pulse-dot" aria-hidden="true" />
            <span className="max-[480.98px]:hidden">{t("status.local")}</span>
          </button>
          {local.open && (
            <div className={cn(popoverClass, "w-[min(340px,calc(100vw-32px))]")} role="dialog" aria-label={t("category.localProcessing")}>
              <p className="mb-2 text-[13px] font-semibold">{t("status.local")} <span className="micro">· {t("p5a.localNoServer")}</span></p>
              <div className="flex items-start gap-2.5 border-t border-border px-0.5 py-2 [&_svg]:shrink-0 [&_svg]:text-accent-ink"><ShieldCheck size={18} /><span><strong className="block text-[13px]">{t("status.ready")}</strong><small className="text-xs leading-relaxed text-muted-foreground">{t("p5a.localReadsInput")}</small></span></div>
              <div className="flex items-start gap-2.5 border-t border-border px-0.5 py-2 [&_svg]:shrink-0 [&_svg]:text-accent-ink"><Globe2 size={18} /><span><strong className="block text-[13px]">{t("home.offlineReady")}</strong><small className="text-xs leading-relaxed text-muted-foreground">{t("p5a.localOfflineBody")}</small></span></div>
              <div className="flex items-start gap-2.5 border-t border-border px-0.5 py-2 [&_svg]:shrink-0 [&_svg]:text-accent-ink"><BookOpen size={18} /><span><strong className="block text-[13px]">{t("p5a.localMetaTitle")}</strong><small className="text-xs leading-relaxed text-muted-foreground">{t("p5a.localMetaBody")}</small></span></div>
              <button className="btn btn--sm mt-1" onClick={() => { local.setOpen(false); navigate("/privacy"); }}>{t("home.privacyLink")} <ChevronDown size={14} /></button>
            </div>
          )}
        </div>
        <KeepAwakeButton />
        <button className={iconBtnClass} onClick={toggleThemeSafe} aria-label={t("shell.toggleTheme")} title={t("shell.toggleTheme")} data-qa="theme-toggle">
          <ThemeIcon />
        </button>
        <button className={cn(iconBtnClass, "max-[620.98px]:hidden")} onClick={() => setShortcutsOpen(true)} aria-label={t("shell.shortcuts")} title={t("shell.shortcutsTitle")}><Keyboard size={17} /></button>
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
    <button className={cn(iconBtnClass, active && "border-primary bg-primary/15 text-accent-ink")} onClick={() => void toggle()} aria-pressed={active} aria-label={active ? "Allow display to sleep" : "Keep display awake"} title={active ? "Allow display to sleep" : "Keep display awake"}>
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
  // Remove Vite's deployment base before rebuilding the localized route. This
  // keeps language switching correct for both `/` and repository subpaths.
  const baseRoot = localeHref("/");
  const base = baseRoot === "/" ? "" : baseRoot;
  const pathname = base && (window.location.pathname === base || window.location.pathname.startsWith(`${base}/`))
    ? window.location.pathname.slice(base.length) || "/"
    : window.location.pathname;
  const parts = pathname.split("/").filter(Boolean);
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
    <nav
      className="bottom-tabs fixed inset-x-3 bottom-[calc(10px+env(safe-area-inset-bottom,0px))] z-40 grid h-[60px] grid-cols-5 min-[901px]:hidden gap-1 rounded-full border border-border bg-card/95 p-[5px] shadow-lg backdrop-blur"
      aria-label={t("shell.mobileNav")}
    >
      {items.map(({ path, label, icon: Icon, action }) => {
        const active = location.route.kind === "home" && path === "/"
          || location.route.kind === "page" && path === `/${location.route.id}`;
        return (
          <button
            key={path}
            className={cn(
              "bottom-tabs__item flex flex-col items-center justify-center gap-0.5 rounded-full text-[10px] font-medium text-muted-foreground transition-colors [&_svg]:size-[18px]",
              active && "bg-primary/15 font-semibold text-accent-ink",
            )}
            onClick={action ?? (() => navigate(path))}
            aria-current={active ? "page" : undefined}
          >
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
  const itemClass = (active: boolean) =>
    cn(
      "drawer__item flex min-h-11 w-full items-center gap-2.5 rounded-md px-2.5 text-start text-sm text-sidebar-foreground/85 hover:bg-sidebar-accent hover:text-sidebar-accent-foreground",
      active && "bg-sidebar-accent font-medium text-sidebar-accent-foreground",
    );
  const item = (path: string, label: string, Icon: LucideIcon, badge?: number) => (
    <button key={path} className={itemClass(location.route.kind === "home" && path === "/" || location.route.kind === "page" && path === `/${location.route.id}`)} onClick={() => go(path)}>
      <Icon size={17} className="shrink-0" /><span>{label}</span>{badge ? <small className="ms-auto font-mono text-[11px] text-muted-foreground">{badge}</small> : null}
    </button>
  );
  return (
    <>
      <button className="drawer-scrim fixed inset-0 z-[70] block bg-black/40" onClick={onClose} aria-label={t("shell.closeNav")} />
      <aside className="drawer fixed bottom-0 start-0 top-0 z-[71] flex w-[min(300px,84vw)] flex-col border-e border-sidebar-border bg-sidebar p-4 shadow-lg" aria-label={t("shell.allNav")}>
        <div className="mb-3.5 flex items-center justify-between">
          <span className="inline-flex items-center gap-2 text-[17px] font-semibold tracking-tight" dir="ltr">
            <span className="grid size-7 place-items-center rounded-md bg-primary text-[13px] font-bold text-primary-foreground">T</span>
            Tool<em className="not-italic text-accent-ink">Kit</em>
          </span>
          <button className={iconBtnClass} onClick={onClose} aria-label={t("shell.closeNav")}><X size={17} /></button>
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto">
          <div className="space-y-1">
            {item("/", t("nav.home"), Home)}
            {item("/favorites", t("nav.favorites"), Heart, favorites.length)}
            {item("/recent", t("nav.recent"), BookOpen, recentTools.length)}
          </div>
          <div className="mt-3 space-y-1 border-t border-sidebar-border pt-3">
            <p className="micro px-2.5 pb-1.5">{t("nav.categories")}</p>
            {visibleCategories(categories).map((category) => (
              <button key={category.id} className={itemClass(location.route.kind === "category" && location.route.id === category.id)} onClick={() => go(`/${category.id}`)}>
                <span className="size-[9px] shrink-0 rounded-full" style={{ background: category.accent }} />
                <span>{category.label}</span><small className="ms-auto font-mono text-[11px] text-muted-foreground">{category.count}</small>
              </button>
            ))}
          </div>
          <div className="mt-3 space-y-1 border-t border-sidebar-border pt-3">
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
  return <span className="inline-block text-base leading-none text-muted-foreground" aria-hidden="true">{children ?? "/"}</span>;
}

export { localeHref };
