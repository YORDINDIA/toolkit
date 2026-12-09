import { useEffect, useMemo, useRef, useState } from "react";
import { PDFDocument, StandardFonts, rgb } from "@cantoo/pdf-lib";
import {
  ArrowLeft, ArrowRight, Check, Copy, Download, FileText, RotateCcw, RotateCw,
  Sparkles, Square, Trash2, Upload, X,
} from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import { inspectPdf, renderPages, type PdfPageInfo } from "./helpers/pdfjs";
import { t as coreT } from "../../core/i18n";

const MODES = [
  ["studio", "shell.workspace"],
  ["editor", "tool.pdfStudio.modeEditor"],
  ["viewer", "tool.pdfStudio.modeViewer"],
  ["organizer", "tool.pdfStudio.modeOrganizer"],
  ["flatten", "tool.pdfStudio.modeFlatten"],
] as const;

interface PageThumb {
  page: number;
  url: string;
  width: number;
  height: number;
}

interface MarkDraft {
  type: "highlight" | "underline" | "strikeout" | "note" | "rectangle";
  page: number;
  x: number;
  y: number;
  width: number;
  height: number;
  color?: string;
  text?: string;
}

function formatBytes(value: number): string {
  if (!Number.isFinite(value) || value <= 0) return "0 B";
  const units = ["B", "KB", "MB"];
  let size = value;
  let idx = 0;
  while (size >= 1024 && idx < units.length - 1) {
    size /= 1024;
    idx += 1;
  }
  return `${size >= 100 || idx === 0 ? Math.round(size) : size.toFixed(1)} ${units[idx]}`;
}

async function createSamplePdf(): Promise<File> {
  const doc = await PDFDocument.create();
  const font = await doc.embedFont(StandardFonts.Helvetica);
  const bold = await doc.embedFont(StandardFonts.HelveticaBold);
  for (let i = 1; i <= 3; i += 1) {
    const page = doc.addPage([595, 842]);
    page.drawRectangle({ x: 40, y: 760, width: 515, height: 42, color: rgb(0.95, 0.94, 0.91) });
    page.drawText(`ToolKit Sample PDF — Page ${i}`, { x: 56, y: 775, size: 16, font: bold, color: rgb(0.11, 0.11, 0.1) });
    page.drawText("This document was generated in your browser for local testing.", { x: 56, y: 710, size: 12, font, color: rgb(0.3, 0.29, 0.27) });
    page.drawText("Use Organizer to reorder, rotate, or extract pages, or Editor to stamp marks.", { x: 56, y: 684, size: 11, font, color: rgb(0.4, 0.38, 0.35) });
  }
  const bytes = await doc.save();
  return new File([bytes as BlobPart], "sample-document.pdf", { type: "application/pdf" });
}

function PdfStudioSurface({ spec, input, result, status, progress, error, setInput, run, cancel, download, copy, t: translate }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const fileRef = useRef<HTMLInputElement>(null);
  const opts = (input.options ?? {}) as Record<string, unknown>;
  const mode = String(opts.mode ?? spec.preset?.mode ?? "studio");
  const files = input.files ?? [];
  const modeKey = MODES.find((m) => m[0] === mode)?.[1];

  const [thumbs, setThumbs] = useState<PageThumb[]>([]);
  const [pageInfos, setPageInfos] = useState<PdfPageInfo[]>([]);
  const [thumbLoading, setThumbLoading] = useState(false);
  const [thumbError, setThumbError] = useState("");
  const [selectedPages, setSelectedPages] = useState<number[]>([]);
  const [pageOrder, setPageOrder] = useState<number[]>([]);
  const [activePage, setActivePage] = useState(1);
  const [viewerZoom, setViewerZoom] = useState(1);
  const [marks, setMarks] = useState<MarkDraft[]>([]);
  const [markType, setMarkType] = useState<MarkDraft["type"]>("highlight");
  const [markText, setMarkText] = useState("Approved");
  const [showRawJson, setShowRawJson] = useState(false);
  const [copied, setCopied] = useState(false);

  const setOpt = (key: string, value: unknown) => {
    setInput({ options: { ...opts, mode, [key]: value } });
  };

  const primaryFile = files[0];

  useEffect(() => {
    const controller = new AbortController();
    let createdUrls: string[] = [];

    if (!primaryFile) {
      setThumbs([]);
      setPageInfos([]);
      setSelectedPages([]);
      setPageOrder([]);
      setThumbError("");
      return;
    }

    setThumbLoading(true);
    setThumbError("");

    void (async () => {
      try {
        const bytes = new Uint8Array(await primaryFile.arrayBuffer());
        if (controller.signal.aborted) return;
        const ctx = { signal: controller.signal };
        const info = await inspectPdf(bytes, ctx);
        if (controller.signal.aborted) return;
        setPageInfos(info.pageInfo);
        const order = info.pageInfo.map((p) => p.page);
        setPageOrder(order);
        setSelectedPages([]);
        setActivePage(1);

        const maxPreview = Math.min(info.pages, 24);
        const pagesToRender = Array.from({ length: maxPreview }, (_, i) => i + 1);
        const rendered = await renderPages(bytes, { scale: 0.55, format: "jpeg", quality: 0.78, pages: pagesToRender }, ctx);
        if (controller.signal.aborted) return;
        const nextThumbs = rendered.map((r) => {
          const url = URL.createObjectURL(r.blob);
          createdUrls.push(url);
          return { page: r.page, url, width: r.width, height: r.height };
        });
        setThumbs(nextThumbs);
      } catch (cause) {
        if (!controller.signal.aborted) {
          setThumbError(cause instanceof Error ? cause.message : "Could not render PDF thumbnails.");
        }
      } finally {
        if (!controller.signal.aborted) setThumbLoading(false);
      }
    })();

    return () => {
      controller.abort();
      createdUrls.forEach((u) => URL.revokeObjectURL(u));
    };
  }, [primaryFile]);

  const resultPdfUrl = useMemo(() => {
    const file = result?.files?.[0];
    return file && file.blob.type === "application/pdf" ? URL.createObjectURL(file.blob) : "";
  }, [result]);

  useEffect(() => () => { if (resultPdfUrl) URL.revokeObjectURL(resultPdfUrl); }, [resultPdfUrl]);

  const syncSelected = (next: number[]) => {
    setSelectedPages(next);
    setOpt("pages", next.length ? next.join(",") : "");
  };

  const togglePageSelection = (page: number) => {
    setActivePage(page);
    const next = selectedPages.includes(page)
      ? selectedPages.filter((p) => p !== page)
      : [...selectedPages, page].sort((a, b) => a - b);
    syncSelected(next);
  };

  const moveOrder = (index: number, delta: -1 | 1) => {
    const target = index + delta;
    if (target < 0 || target >= pageOrder.length) return;
    const next = [...pageOrder];
    const [moved] = next.splice(index, 1);
    next.splice(target, 0, moved);
    setPageOrder(next);
    setOpt("order", next.join(","));
  };

  const addMarkOnPage = (page: number, x = 60, y = 660) => {
    const nextMark: MarkDraft = {
      type: markType,
      page,
      x: Math.round(x),
      y: Math.round(y),
      width: markType === "note" ? 160 : 180,
      height: markType === "highlight" ? 18 : 24,
      color: markType === "highlight" ? "#fde047" : "#ef4444",
      text: markType === "note" ? (markText || "Note") : undefined,
    };
    const next = [...marks, nextMark];
    setMarks(next);
    setOpt("marks", JSON.stringify(next));
  };

  const thumbByPage = useMemo(() => new Map(thumbs.map((t) => [t.page, t])), [thumbs]);
  const activeThumb = thumbByPage.get(activePage);
  const activeInfo = pageInfos.find((p) => p.page === activePage);

  // The viewer makes no new file. Its real export is the loaded PDF, saved unchanged.
  const saveOriginal = () => {
    const source = input.files?.[0];
    if (!source) return;
    const url = URL.createObjectURL(source);
    const a = document.createElement("a");
    a.href = url;
    a.download = source.name;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  const handleCopy = () => {
    const text = result?.text ?? (result?.metadata ? JSON.stringify(result.metadata, null, 2) : "");
    if (!text) return;
    copy(text);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1600);
  };

  return (
    <section className="feature-surface pdf-studio-surface" aria-label={t("tool.pdfStudio.studioAria")}>
      <input
        ref={fileRef}
        type="file"
        accept="application/pdf,.pdf"
        multiple={mode === "studio"}
        className="sr-only"
        aria-label={t("tool.pdfStudio.chooseFileAria")}
        onChange={(e) => {
          const incoming = Array.from(e.target.files ?? []);
          if (incoming.length) setInput({ files: mode === "studio" ? [...files, ...incoming] : [incoming[0]] });
          e.target.value = "";
        }}
      />

      {/* Top Mode & Action Bar */}
      <div className="pane" style={{ minHeight: "auto", padding: "12px 16px" }}>
        <div className="pane__actions" style={{ marginTop: 0 }}>
          <div className="pane__tabs" style={{ marginBottom: 0, flex: "1 1 360px" }}>
            {MODES.map(([value, label]) => (
              <button
                key={value}
                type="button"
                className={mode === value ? "is-active" : ""}
                onClick={() => setInput({ options: { ...opts, mode: value } })}
              >
                {t(label)}
              </button>
            ))}
          </div>

          <button type="button" className="btn btn--quiet btn--sm" onClick={() => fileRef.current?.click()}>
            <Upload size={14} /> {files.length ? t("tool.pdfStudio.addReplacePdf") : t("tool.pdfStudio.choosePdf")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" onClick={() => void createSamplePdf().then((f) => setInput({ files: [f] }))}>
            <Sparkles size={14} /> {t("tool.pdfStudio.samplePdf")}
          </button>

          {status === "running" ? (
            <button type="button" className="btn btn--quiet btn--sm" onClick={cancel}>
              <Square size={14} /> {t("action.cancel")}
            </button>
          ) : (
            <button type="button" className="btn btn--primary btn--sm" disabled={!files.length} onClick={run}>
              {mode === "flatten" ? t("tool.pdfStudio.flattenPdf") : mode === "editor" ? t("tool.pdfStudio.applyEdits") : mode === "organizer" ? t("tool.pdfStudio.applyPageOp") : files.length > 1 ? t("tool.pdfStudio.mergeRun") : t("action.run")}
            </button>
          )}
        </div>
      </div>

      {!files.length ? (
        <div
          className="dropzone card"
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => {
            e.preventDefault();
            const incoming = Array.from(e.dataTransfer.files).filter((f) => f.type === "application/pdf" || /\.pdf$/i.test(f.name));
            if (incoming.length) setInput({ files: incoming });
          }}
        >
          <FileText size={24} />
          <strong>{t("tool.pdfStudio.dropOpen", { mode: modeKey ? t(modeKey) : "PDF Studio" })}</strong>
          <span className="muted">{t("tool.pdfStudio.dropBody")}</span>
          <div className="dropzone__actions">
            <button type="button" className="btn btn--primary btn--sm" onClick={() => fileRef.current?.click()}>{t("tool.pdfStudio.choosePdf")}</button>
            <button type="button" className="btn btn--quiet btn--sm" onClick={() => void createSamplePdf().then((f) => setInput({ files: [f] }))}>{t("tool.pdfStudio.loadSamplePdf")}</button>
          </div>
        </div>
      ) : (
        <div className="surface-grid">
          {/* Left: Visual Page Grid / Viewer */}
          <div className="pane" style={{ minHeight: 460 }}>
            <div className="pane__head">
              <div>
                <span className="micro">{primaryFile.name} · {formatBytes(primaryFile.size)}</span>
                <strong>{pageInfos.length ? t("tool.pdfStudio.pageCount", { count: pageInfos.length }) : t("tool.pdfStudio.loadingPages")}</strong>
              </div>
              <div style={{ display: "flex", gap: 6, alignItems: "center" }}>
                {selectedPages.length > 0 && (
                  <button type="button" className="btn btn--quiet btn--sm" onClick={() => syncSelected([])}>
                    {t("tool.pdfStudio.clearCount", { count: selectedPages.length })}
                  </button>
                )}
                <button type="button" className="btn btn--quiet btn--sm" onClick={() => setInput({ files: [] })}>
                  <X size={13} /> {t("tool.pdfStudio.clearFile")}
                </button>
              </div>
            </div>

            {thumbLoading && <p className="micro">{t("tool.pdfStudio.renderingThumbs")}</p>}
            {thumbError && <p className="output-notice">{thumbError}</p>}

            {mode === "viewer" && activeThumb ? (
              <div style={{ display: "grid", gap: 12 }}>
                <div style={{ display: "flex", alignItems: "center", gap: 8, flexWrap: "wrap" }}>
                  <button type="button" className="btn btn--quiet btn--sm" disabled={activePage <= 1} onClick={() => setActivePage((p) => Math.max(1, p - 1))}>
                    <ArrowLeft className="icon-flip" size={13} /> {t("tool.pdfStudio.prev")}
                  </button>
                  <span className="micro tnum">{t("tool.pdfStudio.pageOf", { page: activePage, total: pageInfos.length || thumbs.length })}</span>
                  <button type="button" className="btn btn--quiet btn--sm" disabled={activePage >= (pageInfos.length || thumbs.length)} onClick={() => setActivePage((p) => p + 1)}>
                    {t("tool.pdfStudio.next")} <ArrowRight className="icon-flip" size={13} />
                  </button>
                  <span style={{ marginLeft: "auto", display: "inline-flex", gap: 4 }}>
                    {[0.75, 1, 1.4].map((z) => (
                      <button key={z} type="button" className={`chip${viewerZoom === z ? " is-active" : ""}`} onClick={() => setViewerZoom(z)}>
                        {Math.round(z * 100)}%
                      </button>
                    ))}
                  </span>
                </div>
                <div className="feature-surface__stage" style={{ padding: 16, overflow: "auto", maxHeight: 480 }}>
                  <img
                    src={activeThumb.url}
                    alt={t("tool.pdfStudio.pageLabel", { page: activePage })}
                    style={{ width: `${Math.round(activeThumb.width * viewerZoom)}px`, maxWidth: "none", borderRadius: 6, boxShadow: "var(--shadow-2)" }}
                  />
                </div>
              </div>
            ) : (
              <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(128px, 1fr))", gap: 12, alignContent: "start" }}>
                {(pageOrder.length ? pageOrder : thumbs.map((t) => t.page)).map((pageNum, idx) => {
                  const thumb = thumbByPage.get(pageNum);
                  const isSelected = selectedPages.includes(pageNum);
                  const isActive = activePage === pageNum;
                  return (
                    <div
                      key={`${pageNum}-${idx}`}
                      className="card"
                      style={{
                        padding: 8,
                        borderRadius: 12,
                        borderColor: isSelected || isActive ? "var(--primary)" : "var(--rule)",
                        background: isSelected ? "var(--accent-soft)" : "var(--card-2)",
                        display: "grid",
                        gap: 6,
                      }}
                    >
                      <button
                        type="button"
                        onClick={() => {
                          togglePageSelection(pageNum);
                          if (mode === "editor") {
                            // Clicking page sets active page for stamping marks
                            setActivePage(pageNum);
                          }
                        }}
                        style={{ display: "grid", gap: 6, textAlign: "left" }}
                      >
                        {thumb ? (
                          <img src={thumb.url} alt={t("tool.pdfStudio.pageLabel", { page: pageNum })} style={{ width: "100%", borderRadius: 6, border: "1px solid var(--rule)" }} />
                        ) : (
                          <div style={{ height: 140, display: "grid", placeItems: "center", background: "var(--inset)", borderRadius: 6 }}>
                            <span className="micro">{t("tool.pdfStudio.pageLabel", { page: pageNum })}</span>
                          </div>
                        )}
                        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                          <span className="micro tnum">P.{pageNum}</span>
                          {isSelected && <span className="micro" style={{ color: "var(--accent-ink)" }}>{t("tool.pdfStudio.selected")}</span>}
                        </div>
                      </button>

                      {mode === "organizer" && String(opts.op ?? "reorder") === "reorder" && (
                        <div style={{ display: "flex", justifyContent: "space-between", gap: 4 }}>
                          <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 26, padding: "0 8px" }} disabled={idx === 0}
                            onClick={() => moveOrder(idx, -1)} aria-label={t("tool.pdfStudio.movePageEarlier", { page: pageNum })}>
                            <ArrowLeft className="icon-flip" size={12} />
                          </button>
                          <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 26, padding: "0 8px" }} disabled={idx === pageOrder.length - 1}
                            onClick={() => moveOrder(idx, 1)} aria-label={t("tool.pdfStudio.movePageLater", { page: pageNum })}>
                            <ArrowRight className="icon-flip" size={12} />
                          </button>
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>
            )}

            {mode === "studio" && files.length > 1 && (
              <ul className="file-list" style={{ marginTop: 14 }}>
                {files.map((f, i) => (
                  <li key={`${f.name}-${i}`}>
                    <span className="file-list__ext micro">PDF</span>
                    <span>{f.name}</span>
                    <span className="muted tnum">{formatBytes(f.size)}</span>
                    <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 26, padding: "0 8px" }}
                      onClick={() => setInput({ files: files.filter((_, idx) => idx !== i) })}>
                      <Trash2 size={12} />
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>

          {/* Right: Mode Controls & Output */}
          <div className="pane pane--output" style={{ minHeight: 460, gap: 14 }}>
            <div className="pane__head" style={{ marginBottom: 0 }}>
              <div>
                <span className="micro">{t("tool.pdfStudio.inspector")}</span>
                <strong>{t("tool.pdfStudio.controls", { mode: t(modeKey ?? "shell.workspace") })}</strong>
              </div>
            </div>

            {mode === "organizer" && (
              <div style={{ display: "grid", gap: 10 }}>
                <label className="option-field">
                  <span className="option-label">{t("tool.pdfStudio.pageOperation")}</span>
                  <select className="field" value={String(opts.op ?? "reorder")} onChange={(e) => setOpt("op", e.target.value)}>
                    <option value="reorder">{t("tool.pdfStudio.opReorder")}</option>
                    <option value="rotate">{t("tool.pdfStudio.opRotate")}</option>
                    <option value="delete">{t("tool.pdfStudio.opDelete")}</option>
                    <option value="extract">{t("tool.pdfStudio.opExtract")}</option>
                    <option value="crop">{t("tool.pdfStudio.opCrop")}</option>
                  </select>
                </label>

                {String(opts.op ?? "reorder") === "rotate" && (
                  <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                    {[90, 180, 270].map((deg) => (
                      <button key={deg} type="button" className={`chip${Number(opts.degrees ?? 90) === deg ? " is-active" : ""}`}
                        onClick={() => setOpt("degrees", deg)}>
                        <RotateCw size={12} /> {deg}°
                      </button>
                    ))}
                  </div>
                )}

                {String(opts.op ?? "reorder") === "reorder" ? (
                  <label className="option-field">
                    <span className="option-label">{t("tool.pdfStudio.pageOrder")}</span>
                    <input type="text" className="field tnum" value={String(opts.order ?? pageOrder.join(","))}
                      onChange={(e) => setOpt("order", e.target.value)} />
                  </label>
                ) : String(opts.op) !== "crop" && (
                  <label className="option-field">
                    <span className="option-label">{t("tool.pdfStudio.targetPages")}</span>
                    <input type="text" className="field tnum" value={String(opts.pages ?? "")} placeholder={t("tool.pdfStudio.allPagesIfEmpty")}
                      onChange={(e) => setOpt("pages", e.target.value)} />
                  </label>
                )}
              </div>
            )}

            {mode === "editor" && (
              <div style={{ display: "grid", gap: 12 }}>
                <label className="option-field">
                  <span className="option-label">{t("tool.pdfStudio.watermarkLabel")}</span>
                  <input type="text" className="field" value={String(opts.watermark ?? "")} placeholder="CONFIDENTIAL / DRAFT"
                    onChange={(e) => setOpt("watermark", e.target.value)} />
                </label>

                <div className="card" style={{ padding: 12, display: "grid", gap: 10 }}>
                  <span className="micro">{t("tool.pdfStudio.stampBuilder", { page: activePage, size: activeInfo ? `${activeInfo.width}×${activeInfo.height} pt` : "A4" })}</span>
                  <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 8 }}>
                    <select className="field" value={markType} onChange={(e) => setMarkType(e.target.value as MarkDraft["type"])}>
                      <option value="highlight">{t("tool.pdfStudio.highlight")}</option>
                      <option value="note">{t("tool.pdfStudio.textNote")}</option>
                      <option value="rectangle">{t("tool.pdfStudio.rectangle")}</option>
                      <option value="underline">{t("tool.pdfStudio.underline")}</option>
                      <option value="strikeout">{t("tool.pdfStudio.strikeout")}</option>
                    </select>
                    <button type="button" className="btn btn--quiet btn--sm" onClick={() => addMarkOnPage(activePage)}>
                      {t("tool.pdfStudio.stampOnPage", { page: activePage })}
                    </button>
                  </div>
                  {markType === "note" && (
                    <input type="text" className="field" value={markText} placeholder={t("tool.pdfStudio.notePlaceholder")} onChange={(e) => setMarkText(e.target.value)} />
                  )}
                  {marks.length > 0 && (
                    <ul className="file-list" style={{ marginTop: 4 }}>
                      {marks.map((m, i) => (
                        <li key={i}>
                          <span className="file-list__ext micro">P.{m.page}</span>
                          <span>{m.type}{m.text ? `: ${m.text}` : ""}</span>
                          <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 24, padding: "0 8px", marginLeft: "auto" }}
                            onClick={() => {
                              const next = marks.filter((_, idx) => idx !== i);
                              setMarks(next);
                              setOpt("marks", JSON.stringify(next));
                            }}>
                            <X size={12} />
                          </button>
                        </li>
                      ))}
                    </ul>
                  )}
                  <button type="button" className="link micro" onClick={() => setShowRawJson((s) => !s)}>
                    {showRawJson ? t("tool.pdfStudio.hideRawJson") : t("tool.pdfStudio.editMarksJson")}
                  </button>
                  {showRawJson && (
                    <textarea
                      className="field"
                      rows={4}
                      value={typeof opts.marks === "string" ? opts.marks : ""}
                      onChange={(e) => setOpt("marks", e.target.value)}
                    />
                  )}
                </div>
              </div>
            )}

            {mode === "studio" && (
              <p className="muted" style={{ fontSize: 13 }}>
                {files.length > 1
                  ? t("tool.pdfStudio.mergeReady", { count: files.length })
                  : t("tool.pdfStudio.normalizeHint")}
              </p>
            )}

            {mode === "flatten" && (
              <p className="muted" style={{ fontSize: 13 }}>
                {t("tool.pdfStudio.flattenHint")}
              </p>
            )}

            {status === "running" && (
              <div className="workspace-progress">
                <div className="progress-track"><div className="progress-fill" style={{ width: `${Math.max(8, progress)}%` }} /></div>
                <span className="micro tnum">{t("tool.pdfStudio.processing", { percent: Math.round(progress) })}</span>
              </div>
            )}

            {error && (
              <div className="output-error card">
                <strong>{t("tool.pdfStudio.actionFailed")}</strong>
                <p className="muted">{error}</p>
              </div>
            )}

            {result && (
              <div style={{ display: "grid", gap: 10 }}>
                <div className="output-actions" style={{ marginBottom: 0 }}>
                  {mode === "viewer" && input.files?.[0] && (
                    <button type="button" className="btn btn--primary btn--sm" onClick={saveOriginal}>
                      <Download size={14} /> {t("action.download")} {input.files[0].name}
                    </button>
                  )}
                  {(result.files ?? []).map((f, i) => (
                    <button key={f.name} type="button" className="btn btn--primary btn--sm" onClick={() => download(i)}>
                      <Download size={14} /> {t("action.download")} {f.name}
                    </button>
                  ))}
                  {(result.text || result.metadata) && (
                    <button type="button" className="btn btn--quiet btn--sm" onClick={handleCopy}>
                      {copied ? <Check size={14} /> : <Copy size={14} />} {copied ? t("tool.copied") : t("tool.pdfStudio.copyInfo")}
                    </button>
                  )}
                </div>
                {result.notice && <p className="output-notice">{result.notice}</p>}
                {resultPdfUrl && (
                  <iframe className="preview preview--frame" title={t("tool.pdfStudio.processedPreview")} src={resultPdfUrl} style={{ height: 260 }} />
                )}
              </div>
            )}
          </div>
        </div>
      )}
    </section>
  );
}

(PdfStudioSurface as FeatureSurface).managesOptions = true;
export default PdfStudioSurface;
