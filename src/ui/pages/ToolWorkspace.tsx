import {
  useCallback, useEffect, useMemo, useRef, useState,
  type ChangeEvent, type Dispatch, type ReactNode, type RefObject, type SetStateAction,
} from "react";
import DOMPurify from "dompurify";
import {
  ArrowLeft, ArrowUpRight, Check, ChevronDown, ClipboardPaste, Copy, Download,
  FileUp, FolderUp, Layers, LockKeyhole, Play, RotateCcw, Sparkles, Square, Upload, X,
} from "lucide-react";
import { runTool } from "../../core/runner";
import { asset } from "../../core/routes";
import { getSurface, surfaceManagesOptions, type FeatureSurface, type FeatureSurfaceProps, type ToolStatus } from "../../core/ui-contract";
import type {
  ExportFormat, OptionSpec, PreviewKind, ToolResult, ToolSpec,
} from "../../core/types";
import { registry, storage } from "../lib/bridge";
import { categoryVisual, toolIcon } from "../lib/categoryMeta";
import { useApp } from "../lib/context";
import { bytes, fileExtension } from "../lib/format";
import { AccentHeading, StatusPulse } from "../components/Primitives";
import { ExportMenu } from "../components/ExportMenu";
import {
  buildExportOptions, copyableText, ExportError, materialize, pickPrimary, probeEncodeSupport, resolveFormatSource, saveBlob,
  type EncodeSupport, type ExportOption, type ExportSource,
} from "../components/exportOptions";

export function defaults(spec: ToolSpec): Record<string, unknown> {
  return {
    ...Object.fromEntries((spec.options ?? []).map((option) => [
      option.key,
      option.default ?? (option.type === "multiselect" ? [] : option.type === "boolean" ? false : ""),
    ])),
    ...(spec.preset ?? {}),
  };
}

interface Notice {
  tone: "error" | "info";
  text: string;
}

// Accept string for a file input. Omitted for an empty list or any type.
function acceptValue(accepts: unknown): string | undefined {
  const list = Array.isArray(accepts)
    ? accepts.filter((item): item is string => typeof item === "string").map((item) => item.trim()).filter(Boolean)
    : [];
  if (list.length === 0 || list.includes("*/*")) return undefined;
  return list.join(",");
}

export function ToolWorkspace({ spec, recordFiles = true }: { spec: ToolSpec; recordFiles?: boolean }) {
  const { locale, effectiveTheme, favorites, toggleFavorite, navigate, openTool, handoff, setHandoff, t, prefs, setPrefs, refreshRecentFiles } = useApp();
  const [text, setText] = useState("");
  const [files, setFiles] = useState<File[]>([]);
  const [options, setOptions] = useState<Record<string, unknown>>(() => defaults(spec));
  const [status, setStatus] = useState<ToolStatus>("idle");
  const [progress, setProgress] = useState(0);
  const [progressLabel, setProgressLabel] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<ToolResult | null>(null);
  // Revoke a tool's blob preview URL when its result is replaced or the page unmounts.
  useEffect(() => {
    const previewData = result?.preview?.data;
    return () => { if (typeof previewData === "string" && previewData.startsWith("blob:")) URL.revokeObjectURL(previewData); };
  }, [result]);
  const [elapsed, setElapsed] = useState(0);
  const [copied, setCopied] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [relatedOpen, setRelatedOpen] = useState(false);
  const [activeTab, setActiveTab] = useState<"text" | "files">("text");
  const [notice, setNotice] = useState<Notice | null>(null);
  const abortRef = useRef<AbortController | null>(null);
  const runRef = useRef<() => void>(() => undefined);
  const fileRef = useRef<HTMLInputElement>(null);
  const folderRef = useRef<HTMLInputElement>(null);
  const relatedRef = useRef<HTMLDivElement>(null);
  const consumed = useRef<string | null>(null);

  useEffect(() => {
    setText(""); setFiles([]); setOptions(defaults(spec)); setStatus("idle");
    setResult(null); setError(null); setProgress(0); setElapsed(0); setMenuOpen(false); setRelatedOpen(false);
  }, [spec.id]);

  const previousSpec = useRef(spec);
  useEffect(() => {
    const old = previousSpec.current;
    if (old.id !== spec.id) { previousSpec.current = spec; return; }
    const oldDefaults = defaults(old);
    const newDefaults = defaults(spec);
    setOptions((current) => {
      const next = { ...current };
      for (const [key, value] of Object.entries(newDefaults)) {
        const unchanged = !(key in next) || JSON.stringify(next[key]) === JSON.stringify(oldDefaults[key]);
        if (unchanged) next[key] = value;
      }
      return next;
    });
    previousSpec.current = spec;
  }, [spec]);

  useEffect(() => {
    if (!relatedOpen) return;
    const onDown = (event: PointerEvent) => {
      if (relatedRef.current && !relatedRef.current.contains(event.target as Node)) setRelatedOpen(false);
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") { event.stopPropagation(); setRelatedOpen(false); }
    };
    document.addEventListener("pointerdown", onDown);
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("pointerdown", onDown);
      document.removeEventListener("keydown", onKey, true);
    };
  }, [relatedOpen]);

  useEffect(() => {
    if (!handoff || consumed.current === handoff.at.toString()) return;
    consumed.current = handoff.at.toString();
    if (spec.input === "text" && (handoff.files?.length || handoff.text)) {
      setActiveTab("text");
      if (handoff.text) setText(handoff.text);
      const textFile = handoff.files?.find((file) =>
        file.type.startsWith("text/") || /\.(txt|md|csv|tsv|json|jsonl|ya?ml|js|jsx|ts|tsx|py|css|html|xml|log)$/i.test(file.name));
      if (textFile) void textFile.text().then((content) => { if (content) setText(content); }).catch(() => undefined);
    } else if (handoff.files?.length) { setFiles(handoff.files); setActiveTab("files"); }
    else if (handoff.text) { setText(handoff.text); setActiveTab("text"); }
    setHandoff(null);
  }, [handoff, setHandoff, spec.input]);

  useEffect(() => {
    const onPaste = (event: ClipboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (target && (target.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName))) return;
      const pasted = event.clipboardData?.getData("text/plain");
      if (pasted) { setText(pasted); setActiveTab("text"); }
    };
    window.addEventListener("paste", onPaste);
    return () => window.removeEventListener("paste", onPaste);
  }, []);

  // App.tsx sends lk:run-tool for Cmd+Enter. Cmd+O is handled in App.tsx.
  useEffect(() => {
    const onRun = () => runRef.current();
    window.addEventListener("lk:run-tool", onRun);
    return () => window.removeEventListener("lk:run-tool", onRun);
  }, []);

  useEffect(() => () => { abortRef.current?.abort(); }, []);

  const run = useCallback(async () => {
    if (status === "running") return;
    const controller = new AbortController();
    abortRef.current = controller;
    const started = performance.now();
    setStatus("running"); setError(null); setProgress(0); setProgressLabel(""); setResult(null); setCopied(false); setNotice(null);
    try {
      const output = await runTool(spec, {
        text: text || undefined,
        files: files.length ? files : undefined,
        options,
        locale,
      }, {
        signal: controller.signal,
        onProgress: (value, label) => {
          if (controller.signal.aborted) return;
          setProgress(Math.max(0, Math.min(100, value <= 1 ? value * 100 : value)));
          if (label) setProgressLabel(label);
        },
      });
      if (controller.signal.aborted) return;
      setResult(output);
      setProgress(100);
      setElapsed(Math.round(performance.now() - started));
      setStatus("done");
      void storage.pushRecentTool(spec.id);
    } catch (caught) {
      if (controller.signal.aborted || (caught instanceof DOMException && caught.name === "AbortError")) {
        setStatus("idle");
        setProgressLabel(t("status.cancelled"));
        return;
      }
      const message = caught instanceof Error ? caught.message : t("tool.runner.fallbackError");
      setError(message.includes("No implementation registered")
        ? t("tool.runner.unavailable", { name: spec.name })
        : message);
      setStatus("error");
      setElapsed(Math.round(performance.now() - started));
    } finally {
      if (abortRef.current === controller) abortRef.current = null;
    }
  }, [status, spec, text, files, options, locale, t]);



  const cancel = () => { abortRef.current?.abort(); setStatus("idle"); setProgress(0); setProgressLabel(t("status.cancelled")); };

  const [encodeSupport, setEncodeSupport] = useState<EncodeSupport | undefined>(undefined);
  useEffect(() => {
    let live = true;
    void probeEncodeSupport().then((support) => { if (live) setEncodeSupport(support); });
    return () => { live = false; };
  }, []);
  const convertedDetail = t("tool.export.convertedDetail");
  const exportOptions = useMemo(() => buildExportOptions(spec, result, encodeSupport, convertedDetail), [spec, result, encodeSupport, convertedDetail]);
  const primaryOption = useMemo(() => pickPrimary(exportOptions, prefs.exportFormats[spec.id]), [exportOptions, prefs.exportFormats, spec.id]);

  const copy = useCallback(async (value?: string) => {
    const content = value ?? copyableText(result);
    if (!content) {
      setNotice({ tone: "info", text: t("tool.notice.noTextToCopy") });
      return;
    }
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(content);
      } else {
        // WKWebView and non-secure local origins can omit Clipboard API
        // access. A focused, temporary textarea keeps copy working without
        // persisting the result or requiring a network permission.
        const fallback = document.createElement("textarea");
        fallback.value = content;
        fallback.setAttribute("readonly", "");
        fallback.style.position = "fixed";
        fallback.style.opacity = "0";
        document.body.append(fallback);
        fallback.select();
        const copiedByBrowser = document.execCommand("copy");
        fallback.remove();
        if (!copiedByBrowser) throw new Error("Clipboard write was rejected.");
      }
      setCopied(true);
      setNotice(null);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      setNotice({ tone: "error", text: t("tool.notice.copyBlocked") });
    }
  }, [result, t]);

  // The preference is saved only after the download starts.
  const saveSource = useCallback(async (source: ExportSource, preference?: string) => {
    try {
      const { blob, name } = await materialize(source);
      if (blob.size === 0) {
        setNotice({ tone: "error", text: t("tool.notice.emptyOutput") });
        return;
      }
      saveBlob(name, blob);
      setMenuOpen(false);
      setNotice(null);
      if (preference) void setPrefs({ exportFormats: { ...prefs.exportFormats, [spec.id]: preference } });
    } catch (caught) {
      const detail = caught instanceof ExportError ? t(caught.key, caught.vars) : caught instanceof Error ? caught.message : t("tool.notice.fileFallback");
      setNotice({ tone: "error", text: t("tool.notice.saveFailed", { detail }) });
    }
  }, [prefs.exportFormats, setPrefs, spec.id, t]);

  const download = useCallback((fileIndex?: number, format?: ExportFormat) => {
    if (format) {
      const source = resolveFormatSource(format, result, spec.id);
      if (!source) {
        setNotice({ tone: "info", text: t("tool.notice.formatUnavailable", { format: format.toUpperCase() }) });
        return;
      }
      void saveSource(source, format);
      return;
    }
    const chosen = fileIndex !== undefined ? exportOptions.find((option) => option.fileIndex === fileIndex) : undefined;
    const option = chosen ?? primaryOption;
    if (!option) {
      setNotice({ tone: "info", text: t("tool.notice.noFile") });
      return;
    }
    void saveSource(option.source);
  }, [result, spec.id, exportOptions, primaryOption, saveSource, t]);

  const savePick = useCallback((option: ExportOption) => {
    void saveSource(option.source, option.kind === "format" ? option.format : undefined);
  }, [saveSource]);

  const category = registry().CATEGORY_META.find((item) => item.id === spec.category);
  const visual = categoryVisual(spec.category);
  const eyebrowColor = effectiveTheme === "dark" ? visual.darkAccent : visual.accent;
  const related = useMemo(() => registry().toolsForCategory(spec.category).filter((tool) => tool.id !== spec.id).slice(0, 6), [spec]);
  const favorite = favorites.includes(spec.id);

  // Keep the file history in sync for files selected inside a tool. The home
  // drop surface already records its own files, so this callback is shared by
  // the generic surface and custom surfaces without persisting file contents.
  const rememberFiles = useCallback((next: File[]) => {
    setFiles(next);
    if (recordFiles && next.length) void storage.addRecentFile(next.slice(0, 12), spec.id).then(() => refreshRecentFiles());
  }, [recordFiles, refreshRecentFiles, spec.id]);
  const surface = getSurface(spec.impl);
  const managesOptions = surfaceManagesOptions(surface);
  const surfaceProps: FeatureSurfaceProps = { spec, input: { text: text || undefined, files: files.length ? files : undefined, options }, result, status, progress, error, setInput: (patch) => {
    if (patch.text !== undefined) setText(patch.text);
    if (patch.files !== undefined) rememberFiles(patch.files);
    if (patch.options !== undefined) setOptions((current) => ({ ...current, ...patch.options }));
  }, run, cancel, download, copy, t, locale };

  // Generic tools whose declared input is "text" need text before Run. Tools with no input stay runnable.
  const requiresText = spec.input === "text";
  const requiresFiles = spec.input === "file" || spec.input === "files" || spec.input === "folder";
  const inputReady = requiresText ? text.trim().length > 0 : requiresFiles ? files.length > 0 : true;
  const inputHint = requiresText
    ? t("tool.inputHint.text")
    : spec.input === "folder"
    ? t("tool.inputHint.folder")
    : spec.input === "file"
      ? t("tool.inputHint.file")
      : t("tool.inputHint.files");
  // Surfaces check their own input. The generic workspace checks input here.
  const guardedRun = useCallback(() => { if (surface || inputReady) void run(); }, [surface, inputReady, run]);

  useEffect(() => { runRef.current = () => guardedRun(); }, [guardedRun]);

  const howToSteps = useMemo(() => {
    const step1 = spec.input === "none"
      ? t("tool.howTo.openTool", { name: spec.name })
      : spec.input === "text"
        ? t("tool.howTo.typeText")
        : spec.input === "folder" ? t("tool.howTo.dropFolder") : t("tool.howTo.dropFiles");
    const step2 = managesOptions || (spec.options?.length ?? 0) === 0
      ? t("tool.howTo.optionsWorkbench")
      : t("tool.howTo.optionsPanel");
    const step3 = t("tool.howTo.runStep", { run: t("action.run") });
    return [step1, step2, step3];
  }, [spec.name, spec.input, spec.options, managesOptions, t]);

  return (
    <>
      <section className="tool-hero">
        <button className="back-link" onClick={() => navigate(`/${spec.category}`)}><ArrowLeft className="icon-flip" size={15} /> {category?.label ?? t("common.tools")}</button>
        <div className="tool-hero__row">
          <div>
            <p className="micro" style={{ color: eyebrowColor }}>{category?.label ?? spec.category} / {t("tool.localTool")}</p>
            <AccentHeading as="h1">{spec.name}</AccentHeading>
            <p className="lede">{spec.description}</p>
            <div className="tool-hero__meta">
              <span className="pulse-dot" /> {t("tool.runsLocally")} <span>·</span> {spec.input === "none" ? t("tool.noInputRequired") : t("tool.accepts", { kind: spec.input })}
            </div>
          </div>
          <div className="tool-hero__side">
            <figure className="hidden w-[160px] shrink-0 lg:block">
              <img className="aspect-[4/3] w-full rounded-lg border border-border bg-card object-cover" src={asset(`/art/category-${spec.category}.webp`)} alt="" width={1200} height={900} loading="lazy" decoding="async" />
            </figure>
            <div className="tool-hero__actions">
              <button className={`btn btn--quiet${favorite ? " is-favorite" : ""}`} onClick={() => toggleFavorite(spec.id)} aria-pressed={favorite}>
                {favorite ? <Check size={15} /> : <Sparkles size={15} />} {favorite ? t("tool.savedTool") : t("tool.saveTool")}
              </button>
              <span className="local-chip"><LockKeyhole size={13} /> {t("status.local")}</span>
            </div>
            {related.length > 0 && (
              <div className="related-popover" ref={relatedRef}>
                <button
                  className="btn btn--quiet btn--sm"
                  onClick={() => setRelatedOpen((open) => !open)}
                  aria-expanded={relatedOpen}
                  aria-haspopup="dialog"
                >
                  <Layers size={14} /> {t("tool.related")} <ChevronDown size={13} />
                </button>
                {relatedOpen && (
                  <div className="menu-popover menu-popover--wide related-popover__panel" role="dialog" aria-label={t("tool.related")}>
                    <p className="menu-popover__title">{t("tool.related.alsoNeed")}</p>
                    <div className="menu-popover__list">
                      {related.map((tool) => {
                        const Icon = toolIcon(tool);
                        return (
                          <button
                            key={tool.id}
                            className="menu-popover__item"
                            onClick={() => { setRelatedOpen(false); openTool(tool.id); }}
                          >
                            <Icon size={14} />
                            <span>{tool.name}</span>
                            <ArrowUpRight className="icon-flip" size={13} />
                          </button>
                        );
                      })}
                    </div>
                    <div className="related-popover__foot">
                      <button className="link" onClick={() => { setRelatedOpen(false); navigate(`/${spec.category}`); }}>
                        {t("tool.allCategoryTools", { category: category?.label ?? spec.category })} <ArrowUpRight className="icon-flip" size={13} />
                      </button>
                    </div>
                  </div>
                )}
              </div>
            )}
          </div>
        </div>
      </section>

      {notice && (
        <p className={`workspace-notice workspace-notice--${notice.tone}`} role={notice.tone === "error" ? "alert" : "status"} data-qa="tool-notice">{notice.text}</p>
      )}
      <section className={`workspace${managesOptions ? " workspace--full" : ""}`}>
        <div className="workspace__main">
          {surface ? (
            <div className="custom-surface card graph-paper"><SurfaceRenderer surface={surface} props={surfaceProps} /></div>
          ) : (
            <GenericToolSurface
              spec={spec} text={text} setText={setText} files={files} setFiles={rememberFiles}
              activeTab={activeTab} setActiveTab={setActiveTab} fileRef={fileRef} folderRef={folderRef}
              status={status} progress={progress} progressLabel={progressLabel} result={result}
              error={error} copied={copied} menuOpen={setMenuOpen} menuIsOpen={menuOpen}
              run={guardedRun} cancel={cancel} copy={copy} download={download} t={t}
              exportOptions={exportOptions} savePick={savePick} copyable={Boolean(copyableText(result))}
              inputReady={inputReady} inputHint={inputHint}
            />
          )}
        </div>
        {!managesOptions && (
          <aside className="workspace__side">
            <OptionsPanel spec={spec} options={options} setOptions={setOptions} t={t} />
          </aside>
        )}
      </section>

      <div className="tool-status" role="status" aria-live="polite" data-qa="tool-status">
        <span className="tool-status__state">
          <StatusPulse once={status === "done"} label={t("status.local")} />
          {status === "running" ? t("status.running") : status === "done" ? t("status.done") : status === "error" ? t("status.error") : t("status.ready")}
        </span>
        {progressLabel && <span>{progressLabel}</span>}
        {elapsed > 0 && <span className="tnum">{elapsed} ms</span>}
        <span className="tool-status__spacer" />
        <span className="micro">{t("tool.processedInTab")}</span>
      </div>

      {related.length > 0 && (
        <section className="section section--tight">
          <div className="section-head">
            <AccentHeading as="h2">{t("tool.related")}</AccentHeading>
            <button className="link" onClick={() => navigate(`/${spec.category}`)}>{t("tool.allCategoryTools", { category: category?.label ?? spec.category })} <ArrowUpRight className="icon-flip" size={13} /></button>
          </div>
          <div className="related-grid">
            {related.map((tool) => (
              <button key={tool.id} className="related-item card card--lift" data-qa="card-lift" onClick={() => openTool(tool.id)}>
                <strong>{tool.name}</strong><span className="muted">{tool.description}</span><ArrowUpRight className="icon-flip" size={14} />
              </button>
            ))}
          </div>
        </section>
      )}

      <section className="section tool-notes card graph-paper">
        <div>
          <AccentHeading as="h2">{t("tool.howTo")}</AccentHeading>
          <p className="prose">{spec.name} — {t("tool.howItWorksBody")}</p>
          <ol className="how-to-steps">
            {howToSteps.map((step, index) => (
              <li key={step}>
                <span className="how-to-steps__num micro tnum">{String(index + 1).padStart(2, "0")}</span>
                <span>{step}</span>
              </li>
            ))}
          </ol>
          {spec.keywords.length > 0 && (
            <div className="keyword-chips" aria-label={t("tool.keywords")}>
              {spec.keywords.slice(0, 8).map((kw) => (
                <span className="tag" key={kw}>{kw}</span>
              ))}
            </div>
          )}
        </div>
        <div>
          <AccentHeading as="h2">{t("tool.goodToKnow")}</AccentHeading>
          <details className="faq"><summary>{t("tool.faqWhereTitle")}<ChevronDown size={15} /></summary><p>{t("tool.faqWhereBody")}</p></details>
          <details className="faq"><summary>{t("tool.faqCancelTitle")}<ChevronDown size={15} /></summary><p>{t("tool.faqCancelBody")}</p></details>
          <details className="faq"><summary>{t("tool.faqKeepTitle")}<ChevronDown size={15} /></summary><p>{t("tool.faqKeepBody")}</p></details>
        </div>
      </section>
    </>
  );
}

function SurfaceRenderer({ surface: Surface, props }: { surface: FeatureSurface; props: FeatureSurfaceProps }) {
  return <Surface {...props} />;
}

interface GenericProps {
  spec: ToolSpec;
  text: string;
  setText: (value: string) => void;
  files: File[];
  setFiles: (value: File[]) => void;
  activeTab: "text" | "files";
  setActiveTab: (value: "text" | "files") => void;
  fileRef: RefObject<HTMLInputElement | null>;
  folderRef: RefObject<HTMLInputElement | null>;
  status: ToolStatus;
  progress: number;
  progressLabel: string;
  result: ToolResult | null;
  error: string | null;
  copied: boolean;
  menuOpen: (open: boolean) => void;
  menuIsOpen: boolean;
  run: () => void;
  cancel: () => void;
  copy: (value?: string) => void;
  download: (index?: number, format?: ExportFormat) => void;
  exportOptions: ExportOption[];
  savePick: (option: ExportOption) => void;
  copyable: boolean;
  inputReady: boolean;
  inputHint: string;
  t: (key: string, vars?: Record<string, string | number>) => string;
}

function GenericToolSurface(props: GenericProps) {
  const {
    spec, text, setText, files, setFiles, activeTab, setActiveTab, fileRef, folderRef,
    status, progress, progressLabel, result, error, copied, menuOpen, menuIsOpen, run, cancel,
    copy, download, t, exportOptions, savePick, copyable, inputReady, inputHint,
  } = props;
  const outputHeading = useRef<HTMLElement>(null);
  const lastStatus = useRef(status);
  const accept = acceptValue(spec.accepts);
  const needsInput = spec.input !== "none";
  const canFiles = ["file", "files", "folder", "camera", "microphone", "screen", "mixed"].includes(spec.input);
  const canText = ["text", "file", "files", "folder", "camera", "microphone", "screen"].includes(spec.input);
  const multiple = spec.multiple || spec.input === "files" || spec.input === "folder";

  // Move focus to the output heading when a run finishes.
  useEffect(() => {
    const previous = lastStatus.current;
    lastStatus.current = status;
    if (previous === "running" && (status === "done" || status === "error")) outputHeading.current?.focus();
  }, [status]);

  const addFiles = (event: ChangeEvent<HTMLInputElement>) => {
    const incoming = Array.from(event.target.files ?? []);
    if (incoming.length) setFiles(multiple ? [...files, ...incoming] : incoming.slice(0, 1));
    event.target.value = "";
  };

  return (
    <div className="generic-surface">
      <div className="pane pane--input">
        <input ref={fileRef} type="file" multiple={multiple} className="sr-only" accept={accept} onChange={addFiles} aria-label={t("action.upload")} data-qa="tool-file-input" />
        <input ref={folderRef} type="file" multiple className="sr-only" {...{ webkitdirectory: "" }} onChange={addFiles} aria-label={t("drop.chooseFolder")} />
        <div className="pane__head">
          <div><span className="micro">{t("tool.input")}</span><strong>{spec.input === "none" ? t("tool.readyToRun") : t("tool.input")}</strong></div>
          <span className="pulse-dot" />
        </div>
        {!needsInput ? (
          <div className="pane__placeholder"><Sparkles size={22} /><strong>{t("tool.noInputNeeded")}</strong><p className="muted">{t("tool.noInputDetail")}</p></div>
        ) : (
          <>
            <div className="pane__tabs" role="tablist" aria-label={t("category.inputKind")}>
              {canText && <button role="tab" data-qa="tool-tab-text" aria-selected={activeTab === "text"} className={activeTab === "text" ? "is-active" : ""} onClick={() => setActiveTab("text")}>{t("tool.textTab")}</button>}
              {canFiles && <button role="tab" data-qa="tool-tab-files" aria-selected={activeTab === "files"} className={activeTab === "files" ? "is-active" : ""} onClick={() => setActiveTab("files")}>{t("tool.files")}{files.length ? ` (${files.length})` : ""}</button>}
            </div>
            {activeTab === "text" && canText ? (
              <textarea
                className="field tool-textarea" data-qa="tool-input"
                value={text}
                onChange={(event) => setText(event.target.value)}
                placeholder={spec.hint ?? t("tool.placeholderDefault")}
                spellCheck={false}
                aria-label={t("tool.textInputLabel")}
              />
            ) : (
              <div className="dropzone card"
                onDragOver={(event) => event.preventDefault()}
                onDrop={(event) => { event.preventDefault(); const incoming = Array.from(event.dataTransfer.files); if (incoming.length) setFiles(multiple ? [...files, ...incoming] : incoming.slice(0, 1)); }}
              >
                <Upload size={22} />
                <strong>{files.length === 1 ? t("tool.files.selectedOne") : files.length > 1 ? t("tool.files.selectedMany", { count: files.length }) : t("action.dropFiles")}</strong>
                <span className="muted">{t("tool.dropzone.hint")}</span>
                <div className="dropzone__actions">
                  <button className="btn btn--quiet btn--sm" onClick={() => fileRef.current?.click()}><FileUp size={14} /> {t("tool.files")}</button>
                  {(multiple || spec.input === "folder") && <button className="btn btn--quiet btn--sm" onClick={() => folderRef.current?.click()}><FolderUp size={14} /> {t("tool.folderButton")}</button>}
                  {files.length > 0 && <button className="btn btn--quiet btn--sm" onClick={() => setFiles([])}><X size={14} /> {t("action.clear")}</button>}
                </div>
                {files.length > 0 && (
                  <ul className="file-list">
                    {files.slice(0, 6).map((file, index) => (
                      <li key={`${file.name}-${index}`}><span className="file-list__ext micro">{fileExtension(file.name)}</span><span>{file.name}</span><span className="muted tnum">{bytes(file.size)}</span></li>
                    ))}
                    {files.length > 6 && <li className="muted">{t("tool.files.more", { count: files.length - 6 })}</li>}
                  </ul>
                )}
              </div>
            )}
            <button className="link btn btn--sm" onClick={() => window.dispatchEvent(new Event("lk:paste"))}><ClipboardPaste size={13} /> {t("tool.pasteClipboard")}</button>
          </>
        )}
        <div className="pane__actions">
          {status === "running" ? (
            <button className="btn btn--quiet" onClick={cancel}><Square size={14} /> {t("action.cancel")}</button>
          ) : (
            <button className="btn btn--primary" data-qa="tool-run" disabled={!inputReady} aria-disabled={!inputReady} aria-describedby={inputReady ? undefined : "tool-run-hint"} onClick={run}><Play size={15} /> {t("action.run")}</button>
          )}
          <span className="micro"><kbd>⌘</kbd><kbd>↵</kbd> {t("tool.runShortcut")}</span>
          {(status === "done" || files.length > 0 || text) && <button className="icon-btn" onClick={() => { setText(""); setFiles([]); }} aria-label={t("tool.resetInput")} title={t("tool.resetInput")}><RotateCcw size={15} /></button>}
        </div>
        {!inputReady && status !== "running" && <p className="run-hint" id="tool-run-hint">{inputHint}</p>}
        {status === "running" && (
          <div className="workspace-progress">
            <div className="progress-track"><div className={`progress-fill${progress <= 0 ? " is-indeterminate" : ""}`} style={{ width: `${Math.max(progress, 4)}%` }} /></div>
            <span className="micro tnum">{progress > 0 ? `${Math.round(progress)}%` : t("tool.working")}{progressLabel ? ` · ${progressLabel}` : ""}</span>
          </div>
        )}
      </div>

      <div className="pane pane--output" aria-live="polite" data-qa="tool-output">
        <div className="pane__head">
          <div><span className="micro">{t("tool.output")}</span><strong ref={outputHeading} tabIndex={-1}>{status === "done" ? t("tool.outputReady") : status === "error" ? t("tool.outputError") : t("tool.outputWaiting")}</strong></div>
          {status === "done" && exportOptions.length > 0 && (
            <ExportMenu
              label={t("action.download")}
              options={exportOptions}
              open={menuIsOpen}
              onOpenChange={menuOpen}
              onPick={savePick}
            />
          )}
        </div>
        {status === "error" ? (
          <div className="output-error card" data-qa="tool-error"><strong>{t("tool.outputRunnerStopped")}</strong><p className="muted">{error}</p><button className="btn btn--quiet btn--sm" onClick={run}>{t("action.tryAgain")} <RotateCcw size={13} /></button></div>
        ) : status === "done" ? (
          <>
            <div className="output-actions" data-qa="tool-output-actions">
              {copyable && <button className="btn btn--quiet btn--sm" onClick={() => void copy()}><Copy size={14} /> {copied ? t("tool.copied") : t("action.copy")}</button>}
              {exportOptions.length > 0 && <button className="btn btn--primary btn--sm" onClick={() => download()}><Download size={14} /> {t("action.download")}</button>}
              {!copyable && exportOptions.length === 0 && <p className="output-note">{t("tool.output.noActions")}</p>}
            </div>
            {result?.notice && <p className="output-notice">{result.notice}</p>}
            <Preview spec={spec} result={result} />
            {result?.metadata && Object.keys(result.metadata).length > 0 && (
              <dl className="metadata-grid" data-qa="tool-metadata">
                {Object.entries(result.metadata).slice(0, 8).map(([key, value]) => <div key={key}><dt className="micro">{key.replace(/([A-Z])/g, " $1")}</dt><dd className="tnum">{String(value)}</dd></div>)}
              </dl>
            )}
          </>
        ) : (
          <div className="pane__placeholder"><span className="empty-glyph"><Sparkles size={20} /></span><strong>{status === "running" ? t("tool.working") : t("status.empty")}</strong><p className="muted">{status === "running" ? progressLabel || t("tool.placeholder.running") : t("tool.placeholder.idle")}</p></div>
        )}
      </div>
    </div>
  );
}

/* ------------------------------- options ---------------------------------- */

function OptionsPanel({ spec, options, setOptions, t }: { spec: ToolSpec; options: Record<string, unknown>; setOptions: Dispatch<SetStateAction<Record<string, unknown>>>; t: (key: string, vars?: Record<string, string | number>) => string }) {
  const set = (key: string, value: unknown) => setOptions((current) => ({ ...current, [key]: value }));
  const accept = acceptValue(spec.accepts);
  const fields = (spec.options ?? []).filter((option) => !option.showWhen || String(options[option.showWhen.key]) === String(option.showWhen.equals));
  return (
    <div className="options-panel card">
      <div className="pane__head"><div><span className="micro">{t("tool.controls")}</span><strong>{t("tool.options")}</strong></div><span className="pulse-dot" /></div>
      {fields.length === 0 ? (
        <p className="muted">{t("tool.noControls")}</p>
      ) : (
        <div className="options-panel__fields">
          {fields.map((option) => <OptionField key={option.key} option={option.label.startsWith("tool.option.") ? { ...option, label: t(option.label) } : option} value={options[option.key]} set={(value) => set(option.key, value)} accept={accept} toolId={spec.id} t={t} />)}
        </div>
      )}
      <button className="link btn btn--sm" onClick={() => setOptions(defaults(spec))}><RotateCcw size={13} /> {t("tool.resetControls")}</button>
    </div>
  );
}

// Tools that open an existing protected file take the current password. Other password fields set a new one.
function passwordAutoComplete(toolId: string, key: string): "current-password" | "new-password" {
  if (/current|existing|unlock|decrypt/i.test(key) || /unlock|decrypt/.test(toolId)) return "current-password";
  return "new-password";
}

function OptionField({ option, value, set, accept, toolId, t }: { option: OptionSpec; value: unknown; set: (value: unknown) => void; accept?: string; toolId: string; t: (key: string, vars?: Record<string, string | number>) => string }) {
  const id = `option-${option.key}`;
  const label = <label htmlFor={id} className="option-label">{option.label}</label>;
  // Password values stay in component state only. The note tells the reader that.
  const help = option.type === "password"
    ? <p className="option-help">{t("tool.option.passwordLocal")}</p>
    : option.help ? <p className="option-help">{option.help}</p> : null;
  let control: ReactNode = null;
  switch (option.type) {
    case "select":
      control = <select id={id} className="field" value={String(value ?? "")} onChange={(event) => set(event.target.value)}>{(option.options ?? []).map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}</select>;
      break;
    case "text":
      control = <input id={id} className="field" type="text" value={String(value ?? "")} placeholder={option.placeholder} onChange={(event) => set(event.target.value)} />;
      break;
    case "password":
      // The value stays in component state. It is not saved to preferences, history, or storage.
      control = (
        <input
          id={id}
          className="field"
          type="password"
          value={String(value ?? "")}
          placeholder={option.placeholder}
          autoComplete={passwordAutoComplete(toolId, option.key)}
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          onChange={(event) => set(event.target.value)}
        />
      );
      break;
    case "textarea":
      control = <textarea id={id} className="field" value={String(value ?? "")} placeholder={option.placeholder} onChange={(event) => set(event.target.value)} />;
      break;
    case "number":
    case "range":
      {
        const isRange = option.type === "range";
        const raw = value === undefined || value === null ? "" : value;
        const numeric = raw === "" ? "" : Number(raw);
        const updateNumber = (next: string) => set(next === "" ? "" : Number(next));
      control = (
        <div className="option-range">
          {isRange && <input id={id} type="range" min={option.min} max={option.max} step={option.step ?? 1} value={Number(raw === "" ? option.min ?? 0 : raw)} onChange={(event) => updateNumber(event.target.value)} />}
          <input id={isRange ? undefined : id} className="field tnum" type="number" min={option.min} max={option.max} step={option.step ?? 1} value={numeric} onChange={(event) => updateNumber(event.target.value)} />
        </div>
      );
      break;
      }
    case "boolean":
      control = <button id={id} className={`toggle${value ? " is-on" : ""}`} role="switch" aria-checked={Boolean(value)} onClick={() => set(!value)}><span /></button>;
      break;
    case "color":
      control = <div className="option-color"><input id={id} type="color" value={String(value ?? "#80cd00")} onChange={(event) => set(event.target.value)} /><span className="micro">{String(value ?? "#80cd00")}</span></div>;
      break;
    case "multiselect": {
      const selected = Array.isArray(value) ? value as string[] : [];
      control = <div className="option-multi">{(option.options ?? []).map((item) => (
        <button key={item.value} className="chip" aria-pressed={selected.includes(item.value)} onClick={() => set(selected.includes(item.value) ? selected.filter((entry) => entry !== item.value) : [...selected, item.value])}>{item.label}</button>
      ))}</div>;
      break;
    }
    case "keyvalue":
      control = <KeyValueField option={option} value={value} set={set} t={t} />;
      break;
    case "file":
      control = <input id={id} className="field" type="file" accept={accept} onChange={(event) => set(event.target.files?.[0] ?? null)} />;
      break;
  }
  return <div className="option-field" data-qa="tool-option">{label}{control}{help}{option.resettable && <button className="link micro" onClick={() => set(option.default ?? "")}>{t("action.reset")}</button>}</div>;
}

interface KeyValueRow {
  id: number;
  key: string;
  val: string;
}

let keyValueSeq = 0;

function rowsFromValue(value: unknown): KeyValueRow[] {
  if (!value || typeof value !== "object" || Array.isArray(value)) return [];
  return Object.entries(value as Record<string, unknown>).map(([key, val]) => ({ id: ++keyValueSeq, key, val: String(val ?? "") }));
}

// Rows with an empty key stay on screen but are not stored.
function recordFromRows(rows: KeyValueRow[]): Record<string, string> {
  return Object.fromEntries(rows.filter((row) => row.key !== "").map((row) => [row.key, row.val]));
}

// Each row keeps its own id. Editing a key never merges rows or reorders them.
function KeyValueField({ option, value, set, t }: { option: OptionSpec; value: unknown; set: (value: unknown) => void; t: (key: string, vars?: Record<string, string | number>) => string }) {
  const [rows, setRows] = useState<KeyValueRow[]>(() => rowsFromValue(value));
  const rowsRef = useRef(rows);

  // Reload rows only when the stored record changes from outside, such as Reset controls.
  useEffect(() => {
    if (JSON.stringify(recordFromRows(rowsFromValue(value))) !== JSON.stringify(recordFromRows(rowsRef.current))) {
      rowsRef.current = rowsFromValue(value);
      setRows(rowsRef.current);
    }
  }, [value]);

  const commit = (next: KeyValueRow[]) => {
    rowsRef.current = next;
    setRows(next);
    set(recordFromRows(next));
  };

  return (
    <div className="option-kv">
      {rows.map((row, index) => (
        <div className="option-kv__row" key={row.id}>
          <input
            className="field"
            value={row.key}
            aria-label={t("tool.kv.keyLabel", { label: option.label, index: index + 1 })}
            onChange={(event) => commit(rowsRef.current.map((entry) => (entry.id === row.id ? { ...entry, key: event.target.value } : entry)))}
          />
          <input
            className="field"
            value={row.val}
            aria-label={t("tool.kv.valueLabel", { label: option.label, index: index + 1 })}
            onChange={(event) => commit(rowsRef.current.map((entry) => (entry.id === row.id ? { ...entry, val: event.target.value } : entry)))}
          />
          <button className="icon-btn" aria-label={t("tool.kv.removeRow")} onClick={() => commit(rowsRef.current.filter((entry) => entry.id !== row.id))}><X size={14} /></button>
        </div>
      ))}
      <button className="btn btn--quiet btn--sm" onClick={() => commit([...rowsRef.current, { id: ++keyValueSeq, key: "", val: "" }])}>{t("tool.kv.addRow")}</button>
    </div>
  );
}

/* ------------------------------- preview ---------------------------------- */

export function Preview({ spec, result }: { spec: ToolSpec; result: ToolResult | null }) {
  const { t } = useApp();
  const kind: PreviewKind = result?.preview?.kind ?? spec.preview ?? "none";
  const urls = useMemo(() => (result?.files ?? []).filter((file) => /^(image|audio|video|application\/pdf)/.test(file.blob.type)).slice(0, 4)
    .map((file) => ({ name: file.name, type: file.blob.type, url: URL.createObjectURL(file.blob) })), [result]);
  useEffect(() => () => urls.forEach((entry) => URL.revokeObjectURL(entry.url)), [urls]);
  const text = result?.text ?? (result?.json !== undefined ? JSON.stringify(result.json, null, 2) : "");

  if (!result) return null;
  if (kind === "image") {
    const image = urls.find((url) => url.type.startsWith("image/"));
    const data = typeof result.preview?.data === "string" ? result.preview.data : null;
    return <div className="preview preview--image">{image ? <img src={image.url} alt={t("tool.preview.resultAlt")} /> : data ? <img src={data} alt={t("tool.preview.resultAlt")} /> : text ? <p>{text}</p> : <p className="muted">{t("tool.preview.noImage")}</p>}</div>;
  }
  if (kind === "html") {
    const html = result.html ?? (typeof result.preview?.data === "string" ? result.preview.data : "");
    return <iframe className="preview preview--frame" title={t("tool.preview.htmlTitle")} sandbox="" srcDoc={DOMPurify.sanitize(html)} />;
  }
  if (kind === "pdf") {
    const pdf = urls.find((url) => url.type === "application/pdf");
    return pdf ? <iframe className="preview preview--frame" title={t("tool.preview.pdfTitle")} src={pdf.url} /> : <p className="muted">{t("tool.preview.downloadPdf")}</p>;
  }
  if (kind === "table") {
    const rows = tableRows(result);
    return <div className="preview preview--table card"><table><thead><tr>{Object.keys(rows[0] ?? {}).map((header) => <th key={header}>{header}</th>)}</tr></thead><tbody>{rows.slice(0, 8).map((row, index) => <tr key={index}>{Object.values(row).map((value, i) => <td key={i}>{String(value)}</td>)}</tr>)}</tbody></table>{rows.length > 8 && <p className="micro">{t("tool.preview.rowsShown", { total: rows.length })}</p>}</div>;
  }
  if (kind === "chart") {
    const values = chartValues(result);
    const max = Math.max(1, ...values.map((entry) => entry.value));
    return <div className="preview preview--chart card">{values.length ? values.slice(0, 10).map((entry, index) => <div key={`${entry.label}-${index}`} className="chart-row"><span>{entry.label}</span><span className="chart-bar"><i style={{ width: `${Math.max(2, entry.value / max * 100)}%` }} /></span><span className="tnum">{entry.value}</span></div>) : <p className="muted">{t("tool.preview.noChartData")}</p>}</div>;
  }
  if (kind === "diff") {
    return <pre className="preview preview--diff">{text.split("\n").slice(0, 120).map((line, index) => <span key={index} className={line.startsWith("+") ? "is-add" : line.startsWith("-") ? "is-remove" : ""}>{line}{"\n"}</span>)}</pre>;
  }
  if (kind === "color") {
    const color = typeof result.preview?.data === "string" ? result.preview.data : text.trim();
    return <div className="preview preview--color"><span className="color-swatch" style={{ background: /^#[0-9a-f]{3,8}$/i.test(color) ? color : "#80cd00" }} /><code>{color || t("tool.preview.noColor")}</code></div>;
  }
  if (kind === "audio" || kind === "video") {
    const url = urls.find((entry) => entry.type.startsWith(kind));
    return url ? <div className="preview preview--media">{kind === "audio" ? <audio controls src={url.url} /> : <video controls src={url.url} />}</div> : <p className="muted">{t("tool.preview.downloadMedia")}</p>;
  }
  if (kind === "mixed") {
    return <div className="preview preview--mixed">{urls.length ? urls.map((entry) => <a key={entry.url} href={entry.url} download={entry.name} className="preview-file"><span className="micro">{fileExtension(entry.name)}</span>{entry.name}<Download size={14} /></a>) : <p className="muted">{t("tool.preview.noDownloadable")}</p>}</div>;
  }
  if (kind === "none") return <div className="preview preview--none"><Check size={18} /><span>{t("tool.preview.complete")}</span></div>;
  return <pre className="preview preview--text">{text || t("tool.preview.noText")}</pre>;
}

function tableRows(result: ToolResult): Array<Record<string, unknown>> {
  const value = result.json ?? result.preview?.data;
  if (Array.isArray(value) && value.every((entry) => entry && typeof entry === "object")) return value as Array<Record<string, unknown>>;
  const text = result.text ?? "";
  const lines = text.split("\n").filter(Boolean);
  if (lines.length < 2) return [];
  const delimiter = lines[0].includes("\t") ? "\t" : ",";
  const headers = lines[0].split(delimiter);
  return lines.slice(1, 40).map((line) => Object.fromEntries(line.split(delimiter).map((cell, index) => [headers[index] ?? `col ${index + 1}`, cell])));
}

function chartValues(result: ToolResult): Array<{ label: string; value: number }> {
  const value = result.json ?? result.preview?.data;
  if (Array.isArray(value)) return value.slice(0, 10).map((entry, index) => {
    if (typeof entry === "number") return { label: String(index + 1), value: entry };
    if (entry && typeof entry === "object") {
      const record = entry as Record<string, unknown>;
      const numeric = Object.entries(record).find(([, item]) => typeof item === "number");
      return { label: String(numeric?.[0] ?? `Item ${index + 1}`), value: Number(numeric?.[1] ?? 0) };
    }
    return { label: `Item ${index + 1}`, value: 0 };
  });
  return Object.entries((result.metadata ?? {})).filter(([, item]) => typeof item === "number").map(([label, item]) => ({ label, value: Number(item) }));
}
