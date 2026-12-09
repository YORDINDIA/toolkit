import { useEffect, useState, type ReactNode } from "react";
import {
  ArrowRight, ArrowUpRight, Check, ClipboardCopy, Cpu, Keyboard,
  LockKeyhole, Monitor, Moon, ShieldCheck, Star, Sun, Trash2, Wifi, WifiOff, X,
} from "lucide-react";
import type { Preferences } from "../../core/types";
import { asset } from "../../core/routes";
import { registry, storage } from "../lib/bridge";
import { useApp } from "../lib/context";
import { bytes, count, timeAgo } from "../lib/format";
import { isApplePlatform, modifierKey } from "../lib/platform";
import { AccentHeading, EmptyState, SectionHead, ToolRow } from "../components/Primitives";

/* ------------------------------- saved pages ------------------------------- */

export function SavedPage({ kind }: { kind: "favorites" | "recent" }) {
  const { favorites, recentTools, recentFiles, navigate, t, locale, refreshRecentFiles } = useApp();
  const api = registry();
  const ids = kind === "favorites" ? favorites : recentTools;
  const tools = ids.map((id) => api.findTool(id) ?? api.TOOLS.find((tool) => tool.id === id)).filter(Boolean) as NonNullable<ReturnType<typeof api.findTool>>[];
  const title = kind === "favorites" ? t("pages.favorites") : t("pages.recent");
  // Set when a remove fails. Successful removes stay silent.
  const [removeFailed, setRemoveFailed] = useState(false);

  return (
    <>
      <section className="simple-hero">
        <p className="eyebrow micro"><span className="pulse-dot" /> {t("p5a.workspaceEyebrow")}</p>
        <AccentHeading as="h1">{title}</AccentHeading>
        <p className="lede">{kind === "favorites" ? t("p5a.favoritesLede") : t("p5a.recentLede")}</p>
        <div className="simple-hero__actions">
          <button className="btn btn--primary" onClick={() => navigate("/")}>{t("nav.browseAll")} <ArrowRight className="icon-flip" size={15} /></button>
          {kind === "recent" && recentFiles.length > 0 && <button className="btn btn--quiet" onClick={() => navigate("/settings")}>{t("p5a.manageHistory")} <Trash2 size={14} /></button>}
        </div>
      </section>
      <section className="section section--tight">
        <SectionHead title={kind === "favorites" ? t("p5a.pinnedTools") : t("p5a.recentlyOpened")} detail={t("category.results", { count: tools.length })} />
        {tools.length ? (
          <div className="card saved-list">
            {tools.map((tool, index) => (
              <ToolRow key={tool.id} tool={tool} index={index} showCategory pinned={kind === "favorites"} />
            ))}
          </div>
        ) : (
          <EmptyState
            art
            icon={kind === "favorites" ? <Star size={22} /> : <Keyboard size={22} />}
            title={kind === "favorites" ? t("p5a.nothingSaved") : t("p5a.noRecentTools")}
            detail={kind === "favorites" ? t("p5a.starHint") : t("p5a.openHint")}
            action={<button className="btn btn--primary btn--sm" onClick={() => navigate("/images")}>{t("p5a.findTool")} <ArrowUpRight className="icon-flip" size={13} /></button>}
          />
        )}
      </section>
      {kind === "recent" && recentFiles.length > 0 && (
        <section className="section">
          <SectionHead title={t("home.recent")} detail={t("p5a.recentFilesDetail")} />
          {removeFailed && <p className="settings-notice" role="alert"><X size={14} /> {t("p5a.removeFailed")}</p>}
          <div className="card recent-files">
            {recentFiles.slice(0, 12).map((record) => (
              <div className="recent-file" key={record.id}>
                <span className="recent-file__thumb">{record.thumb ? <img src={record.thumb} alt="" /> : <span className="micro">{record.format.slice(0, 4)}</span>}</span>
                <span className="recent-file__body">
                  <strong>{record.name}</strong>
                  <span className="micro">
                    {bytes(record.size)} · {timeAgo(record.openedAt, locale)}
                  </span>
                </span>
                <button
                  className="icon-btn"
                  onClick={async () => {
                    const removed = await storage.removeRecentFile(record.id);
                    setRemoveFailed(!removed);
                    await refreshRecentFiles();
                  }}
                  aria-label={t("p5a.removeFile", { name: record.name })}
                >
                  <X size={14} />
                </button>
              </div>
            ))}
          </div>
        </section>
      )}
    </>
  );
}

/* ------------------------------- settings ---------------------------------- */

export function SettingsPage() {
  const { prefs, setPrefs, t, refreshLocalState } = useApp();
  const [estimate, setEstimate] = useState({ usage: 0, quota: 0, records: 0 });
  const [confirmErase, setConfirmErase] = useState(false);
  // ok shows a check mark; error shows a cross and role="alert".
  const [notice, setNotice] = useState<{ kind: "ok" | "error"; text: string } | null>(null);

  useEffect(() => { void storage.estimate().then(setEstimate); }, []);

  const set = <K extends keyof Preferences>(key: K, value: Preferences[K]) => { void setPrefs({ [key]: value } as Partial<Preferences>); };
  const clearHistory = async () => {
    // Both clears run even when one fails. Success is shown only when both return true.
    const toolsCleared = await storage.clearRecentTools();
    const filesCleared = await storage.clearRecentFiles();
    await refreshLocalState();
    setEstimate(await storage.estimate());
    setNotice(toolsCleared && filesCleared
      ? { kind: "ok", text: t("p5a.historyCleared") }
      : { kind: "error", text: t("p5a.historyClearFailed") });
  };
  const erase = async () => {
    const erased = await storage.eraseAll();
    setConfirmErase(false);
    await refreshLocalState();
    setEstimate(await storage.estimate());
    setNotice(erased
      ? { kind: "ok", text: t("p5a.erasedNotice") }
      : { kind: "error", text: t("p5a.eraseFailed") });
  };

  return (
    <>
      <section className="simple-hero privacy-hero">
        <div>
          <p className="eyebrow micro"><span className="pulse-dot" /> {t("pages.settingsEyebrow")}</p>
          <AccentHeading as="h1">{t("pages.settings")}</AccentHeading>
          <p className="lede">{t("pages.settingsLede")}</p>
        </div>
        <figure className="privacy-hero__art card graph-paper">
          <img src={asset("/art/settings.webp")} alt={t("p5a.settingsArtAlt")} width={1152} height={864} loading="lazy" decoding="async" />
        </figure>
      </section>

      <section className="section section--tight settings-grid">
        <div className="settings-card card">
          <SectionHead title={t("pages.settingsAppearance")} detail={t("pages.settingsAppearanceDetail")} />
          <SettingRow label={t("nav.theme")} help={t("pages.settingsThemeHelp")}>
            <div className="segmented" role="group" aria-label={t("nav.theme")} data-qa="theme-group">
              {([["light", Sun, t("common.light")], ["dark", Moon, t("common.dark")], ["system", Monitor, t("common.system")]] as const).map(([value, Icon, label]) => (
                <button key={value} data-qa="theme-option" className={prefs.theme === value ? "is-active" : ""} onClick={() => set("theme", value)} aria-pressed={prefs.theme === value}><Icon size={14} /> {label}</button>
              ))}
            </div>
          </SettingRow>
          <SettingRow label={t("pages.settingsSidebar")} help={t("pages.settingsSidebarHelp")}>
            <Toggle checked={!prefs.sidebarCollapsed} onChange={(value) => set("sidebarCollapsed", !value)} label={t("pages.settingsShowSidebar")} />
          </SettingRow>
          <SettingRow label={t("pages.settingsLocale")} help={t("pages.settingsLocaleHelp")}>
            <span className="setting-value micro">{prefs.locale.toUpperCase()}</span>
          </SettingRow>
        </div>

        <div className="settings-card card">
          <SectionHead title={t("pages.settingsHistory")} detail={t("pages.settingsHistoryDetail")} />
          <SettingRow label={t("pages.settingsRemember")} help={t("pages.settingsRememberHelp")}>
            <Toggle checked={prefs.rememberFiles} onChange={(value) => set("rememberFiles", value)} label={t("pages.settingsRemember")} />
          </SettingRow>
          <SettingRow label={t("pages.settingsExports")} help={t("pages.settingsExportsHelp")}>
            <span className="setting-value micro">{t("p5a.saved", { count: count(Object.keys(prefs.exportFormats ?? {}).length) })}</span>
          </SettingRow>
          <div className="settings-actions">
            <button className="btn btn--quiet btn--sm" data-qa="settings-clear" onClick={() => void clearHistory()}><Trash2 size={14} /> {t("p5a.clearHistory")}</button>
          </div>
        </div>

        <div className="settings-card card">
          <SectionHead title={t("pages.settingsStorage")} detail={t("pages.settingsStorageDetail")} />
          <div className="storage-meter">
            <div className="storage-meter__row"><span className="micro">{t("pages.settingsUsedMetadata")}</span><strong className="tnum">{bytes(estimate.usage)}</strong></div>
            <div className="progress-track"><div className="progress-fill" style={{ width: `${estimate.quota ? Math.max(1, Math.min(100, estimate.usage / estimate.quota * 100)) : 2}%` }} /></div>
            <div className="storage-meter__row"><span className="micro">{t("pages.settingsRecords")}</span><span className="tnum">{count(estimate.records)}</span></div>
            <div className="storage-meter__row"><span className="micro">{t("pages.settingsQuota")}</span><span className="tnum">{estimate.quota ? bytes(estimate.quota) : t("p5a.notReported")}</span></div>
          </div>
          <div className="settings-actions">
            <button className="btn btn--danger btn--sm" onClick={() => setConfirmErase(true)}><Trash2 size={14} /> {t("p5a.eraseAll")}</button>
          </div>
        </div>
      </section>

      {notice && (
        <p className="settings-notice" data-qa="settings-notice" role={notice.kind === "error" ? "alert" : "status"}>
          {notice.kind === "error" ? <X size={14} /> : <Check size={14} />} {notice.text}
        </p>
      )}

      {confirmErase && (
        <div className="modal-backdrop" onMouseDown={() => setConfirmErase(false)}>
          <div className="modal card" data-qa="erase-dialog" role="dialog" aria-modal="true" aria-label={t("pages.settingsConfirmEraseTitle")} onMouseDown={(event) => event.stopPropagation()}>
            <h2>{t("pages.settingsConfirmEraseTitle")}</h2>
            <p className="muted">{t("pages.settingsConfirmEraseBody")}</p>
            <div className="modal__actions">
              <button className="btn btn--quiet" data-qa="erase-keep" onClick={() => setConfirmErase(false)}>{t("p5a.keepData")}</button>
              <button className="btn btn--danger" onClick={() => void erase()}>{t("p5a.eraseEverything")}</button>
            </div>
          </div>
        </div>
      )}
    </>
  );
}

function SettingRow({ label, help, children }: { label: string; help: string; children: ReactNode }) {
  return <div className="setting-row"><div><strong>{label}</strong><p className="muted">{help}</p></div><div>{children}</div></div>;
}

function Toggle({ checked, onChange, label }: { checked: boolean; onChange: (value: boolean) => void; label: string }) {
  return <button className={`toggle${checked ? " is-on" : ""}`} role="switch" aria-checked={checked} aria-label={label} onClick={() => onChange(!checked)}><span /></button>;
}

/* -------------------------------- privacy --------------------------------- */

interface CapabilityRow {
  name: string;
  supported: boolean;
  detail: string;
}

function probeSyncCapabilities(t: (key: string) => string): CapabilityRow[] {
  const webp = (() => {
    try {
      const canvas = document.createElement("canvas");
      canvas.width = 1;
      canvas.height = 1;
      return canvas.toDataURL("image/webp").startsWith("data:image/webp");
    } catch { return false; }
  })();
  return [
    { name: "WebAssembly", supported: typeof WebAssembly === "object", detail: t("p5a.cap.wasm") },
    { name: "Web Workers", supported: typeof Worker === "function", detail: t("p5a.cap.workers") },
    { name: "OffscreenCanvas", supported: typeof OffscreenCanvas !== "undefined", detail: t("p5a.cap.offscreen") },
    { name: "Web Crypto", supported: typeof crypto !== "undefined" && Boolean(crypto.subtle), detail: t("p5a.cap.crypto") },
    { name: "WebP", supported: webp, detail: t("p5a.cap.webp") },
    { name: "AVIF", supported: false, detail: t("p5a.cap.avif") },
    { name: "File System Access", supported: typeof window !== "undefined" && "showOpenFilePicker" in window, detail: t("p5a.cap.fsa") },
    { name: "IndexedDB", supported: typeof indexedDB !== "undefined", detail: t("p5a.cap.idb") },
    { name: "Clipboard", supported: typeof navigator !== "undefined" && Boolean(navigator.clipboard), detail: t("p5a.cap.clipboard") },
    { name: "WebAudio", supported: typeof AudioContext !== "undefined" || (typeof window !== "undefined" && "webkitAudioContext" in window), detail: t("p5a.cap.webaudio") },
  ];
}

export function PrivacyPage() {
  const { navigate, t } = useApp();
  const [online, setOnline] = useState(() => (typeof navigator !== "undefined" ? navigator.onLine : true));
  const [swReady, setSwReady] = useState(() => (typeof navigator !== "undefined" ? Boolean(navigator.serviceWorker?.controller) : false));
  const [capabilities, setCapabilities] = useState<CapabilityRow[]>(() => probeSyncCapabilities(t));

  useEffect(() => {
    const onOnline = () => setOnline(true);
    const onOffline = () => setOnline(false);
    window.addEventListener("online", onOnline);
    window.addEventListener("offline", onOffline);

    if ("serviceWorker" in navigator) {
      void navigator.serviceWorker.ready.then(() => setSwReady(Boolean(navigator.serviceWorker?.controller))).catch(() => undefined);
    }

    // Minimal valid 1x1 AVIF image probe
    const img = new Image();
    img.onload = () => {
      setCapabilities((prev) => prev.map((row) => (row.name === "AVIF" ? { ...row, supported: img.width > 0 } : row)));
    };
    img.onerror = () => {
      setCapabilities((prev) => prev.map((row) => (row.name === "AVIF" ? { ...row, supported: false } : row)));
    };
    img.src = "data:image/avif;base64,AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADybWV0YQAAAAAAAAAoaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAGxpYmF2aWYAAAAADnBpdG0AAAAAAAEAAAAeaWxvYwAAAABEAAABAAEAAAABAAABGgAAAB0AAAAoaWluZgAAAAAAAQAAABppbmZlAgAAAAABAABhdjAxQ29sb3IAAAAAamlwcnAAAABLaXBjbwAAABRpc3BlAAAAAAAAAAEAAAABAAAAEHBpeGkAAAAAAwgICAAAAAxhdjFDgQ0MAAAAABNjb2xybmNseAACAAIABoAAAAAXaXBtYQAAAAAAAAABAAEEAQKDBAAAACVtZGF0EgAKCBgANogQEAwgMg8f8D///8Wf2Q==";

    return () => {
      window.removeEventListener("online", onOnline);
      window.removeEventListener("offline", onOffline);
    };
  }, []);

  const items = [
    { number: "01", title: t("p5a.noUploadsTitle"), body: t("p5a.noUploadsBody") },
    { number: "02", title: t("p5a.noAccountTitle"), body: t("p5a.noAccountBody") },
    { number: "03", title: t("p5a.offlineTitle"), body: t("p5a.offlineBody") },
    { number: "04", title: t("p5a.chooseTitle"), body: t("p5a.chooseBody") },
  ];
  const supportedCount = capabilities.filter((c) => c.supported).length;

  return (
    <>
      <section className="simple-hero privacy-hero">
        <div>
          <p className="eyebrow micro"><LockKeyhole size={13} /> {t("pages.privacyEyebrow")}</p>
          <AccentHeading as="h1">{t("pages.privacyTitle")}</AccentHeading>
          <p className="lede">{t("pages.privacyBody")}</p>
          <p className="muted">{t("p5a.privacyAnalytics")}</p>
          <div className="simple-hero__actions">
            <button className="btn btn--quiet" onClick={() => navigate("/settings")}>{t("p5a.reviewStorage")} <ArrowRight className="icon-flip" size={15} /></button>
            <span className={`offline-pill${online ? " is-online" : " is-offline"}`} role="status">
              {online ? <Wifi size={14} /> : <WifiOff size={14} />}
              <span>{online ? t("status.online") : t("status.offline")}</span>
              <span className="micro">· {swReady ? t("p5a.offlineCache") : t("p5a.liveTab")}</span>
            </span>
          </div>
        </div>
        <figure className="privacy-hero__art card graph-paper">
          <img src={asset("/art/spot-privacy.webp")} alt="" width={1152} height={864} loading="lazy" decoding="async" />
        </figure>
      </section>

      <section className="section section--tight privacy-grid">
        {items.map((item) => (
          <article className="card privacy-card" key={item.number}>
            <span className="micro tnum">{item.number}</span>
            <h2 className="tile-title">{item.title}</h2>
            <p className="muted">{item.body}</p>
          </article>
        ))}
      </section>

      <section className="section section--tight card privacy-capabilities">
        <div className="section-head">
          <div>
            <AccentHeading as="h2">{t("p5a.capabilitiesTitle")}</AccentHeading>
            <p className="muted">{t("p5a.capabilitiesDetail")}</p>
          </div>
          <span className="local-chip"><Cpu size={13} /> {t("p5a.available", { supported: supportedCount, total: capabilities.length })}</span>
        </div>
        <div className="capabilities-grid">
          {capabilities.map((cap) => (
            <div key={cap.name} className={`capability-row${cap.supported ? " is-supported" : ""}`}>
              <div>
                <strong>{cap.name}</strong>
                <span className="muted">{cap.detail}</span>
              </div>
              <span className={`capability-badge micro${cap.supported ? " is-ok" : ""}`}>
                {cap.supported ? t("p5a.supported") : t("p5a.unavailable")}
              </span>
            </div>
          ))}
        </div>
      </section>

      <section className="section section--tight card privacy-detail">
        <AccentHeading as="h2">{t("p5a.storedTitle")}</AccentHeading>
        <ul>
          <li><ShieldCheck size={15} /> {t("p5a.storedPrefs")}</li>
          <li><ShieldCheck size={15} /> {t("p5a.storedFavorites")}</li>
          <li><ShieldCheck size={15} /> {t("p5a.storedFiles")}</li>
          <li><X size={15} /> {t("p5a.storedNever")}</li>
        </ul>
        <button className="link" onClick={() => navigate("/settings")}>{t("p5a.eraseInSettings")} <ArrowUpRight className="icon-flip" size={13} /></button>
      </section>
    </>
  );
}

/* -------------------------------- contact --------------------------------- */

export function ContactPage() {
  const [copied, setCopied] = useState(false);
  const { t } = useApp();
  const note = t("p5a.contact.note");
  return (
    <>
      <section className="simple-hero privacy-hero">
        <div>
          <p className="eyebrow micro"><span className="pulse-dot" /> {t("pages.contact")}</p>
          <AccentHeading as="h1">{t("p5a.contactTitle")}</AccentHeading>
          <p className="lede">{t("pages.contactBody")} {t("p5a.contactLede")}</p>
          <div className="simple-hero__actions">
            <button className="btn btn--primary" onClick={async () => { try { await navigator.clipboard.writeText(note); setCopied(true); window.setTimeout(() => setCopied(false), 1800); } catch { setCopied(false); } }}>
              <ClipboardCopy size={15} /> {copied ? t("tool.copied") : t("p5a.copyNote")}
            </button>
          </div>
        </div>
        <figure className="privacy-hero__art card graph-paper">
          <img src={asset("/art/contact.webp")} alt={t("p5a.contactArtAlt")} width={1152} height={864} loading="lazy" decoding="async" />
        </figure>
      </section>
      <section className="section section--tight contact-grid">
        <div className="card"><h2 className="tile-title">{t("p5a.contactHelpsTitle")}</h2><p className="muted">{t("p5a.contactHelpsBody")}</p></div>
        <div className="card"><h2 className="tile-title">{t("p5a.contactNoAnswerTitle")}</h2><p className="muted">{t("p5a.contactNoAnswerBody")}</p></div>
      </section>
    </>
  );
}

/* ------------------------------- shortcuts --------------------------------- */

// MOD is replaced at render time by the platform modifier: Command on Apple, Ctrl elsewhere.
const MOD = "MOD";
// Launcher chord: Control and Option on Apple platforms, Ctrl and Alt elsewhere. Labels come from keyLabel.
const CTRL = "CTRL";
const ALT = "ALT";
const SHORTCUTS: Array<{ keys: string[]; label: string; scope: "global" | "workspace" }> = [
  { keys: [MOD, "K"], label: "p5a.sc.palette", scope: "global" },
  { keys: [CTRL, ALT, "Space"], label: "p5a.sc.palette", scope: "global" },
  { keys: ["/"], label: "p5a.sc.search", scope: "global" },
  { keys: ["⇧", "?"], label: "p5a.sc.shortcuts", scope: "global" },
  { keys: ["↑", "↓"], label: "p5a.sc.moveResults", scope: "global" },
  { keys: ["Esc"], label: "p5a.sc.close", scope: "global" },
  { keys: [MOD, "O"], label: "p5a.sc.open", scope: "workspace" },
  { keys: [MOD, "V"], label: "p5a.sc.paste", scope: "workspace" },
  { keys: [MOD, "↵"], label: "p5a.sc.run", scope: "workspace" },
  { keys: [MOD, "E"], label: "p5a.sc.export", scope: "workspace" },
];

function keyLabel(key: string): string {
  if (key === MOD) return modifierKey();
  if (key === CTRL) return isApplePlatform() ? "⌃" : "Ctrl";
  if (key === ALT) return isApplePlatform() ? "⌥" : "Alt";
  return key;
}

export function ShortcutTable() {
  const { t } = useApp();
  return (
    <div className="shortcut-table card">
      {SHORTCUTS.map((shortcut) => (
        <div className="shortcut-row" key={shortcut.keys.join(" ")}>
          <span>{t(shortcut.label)}</span>
          <span className="shortcut-keys">{shortcut.keys.map((key) => <kbd key={key}>{keyLabel(key)}</kbd>)}</span>
        </div>
      ))}
    </div>
  );
}

export function ShortcutsPage() {
  const { t, navigate } = useApp();
  return (
    <>
      <section className="simple-hero">
        <p className="eyebrow micro"><Keyboard size={13} /> {t("pages.shortcutsEyebrow")}</p>
        <AccentHeading as="h1">{t("pages.shortcuts")}</AccentHeading>
        <p className="lede">{t("pages.shortcutsLede")}</p>
      </section>
      <section className="section section--tight"><ShortcutTable /></section>
      <section className="section section--tight"><button className="btn btn--quiet" onClick={() => navigate("/")}>{t("nav.home")} <ArrowRight className="icon-flip" size={15} /></button></section>
    </>
  );
}

export function ShortcutsDialog() {
  const { setShortcutsOpen, t } = useApp();
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") setShortcutsOpen(false); };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [setShortcutsOpen]);
  return (
    <div className="modal-backdrop" onMouseDown={() => setShortcutsOpen(false)}>
      <div className="modal modal--wide card" role="dialog" aria-modal="true" aria-label={t("pages.shortcuts")} onMouseDown={(event) => event.stopPropagation()}>
        <div className="modal__head"><h2>{t("pages.shortcuts")}</h2><button className="icon-btn" onClick={() => setShortcutsOpen(false)} aria-label={t("action.close")}><X size={16} /></button></div>
        <ShortcutTable />
      </div>
    </div>
  );
}
