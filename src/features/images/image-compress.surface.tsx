import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Check, Copy, Download, FileImage, RotateCcw, Sparkles, Square, Upload, X } from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";
import { canEncode } from "./helpers/canvas";
import { resolveAvifFormat } from "./helpers/avif-fallback";

type Translate = (key: string, vars?: Record<string, string | number>) => string;

const englishT: Translate = (key, vars) => coreT(key, "en", vars);

interface ImageDims {
  width: number;
  height: number;
}

function formatBytes(value: number): string {
  if (!Number.isFinite(value) || value <= 0) return "0 B";
  const units = ["B", "KB", "MB", "GB"];
  let size = value;
  let idx = 0;
  while (size >= 1024 && idx < units.length - 1) {
    size /= 1024;
    idx += 1;
  }
  return `${size >= 100 || idx === 0 ? Math.round(size) : size.toFixed(1)} ${units[idx]}`;
}

async function readImageDims(blob: Blob): Promise<ImageDims | null> {
  try {
    if (typeof createImageBitmap === "function") {
      const bmp = await createImageBitmap(blob);
      const dims = { width: bmp.width, height: bmp.height };
      bmp.close();
      return dims;
    }
  } catch {
    /* fallback to Image */
  }
  return new Promise((resolve) => {
    const url = URL.createObjectURL(blob);
    const img = new Image();
    img.onload = () => {
      URL.revokeObjectURL(url);
      resolve({ width: img.naturalWidth, height: img.naturalHeight });
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      resolve(null);
    };
    img.src = url;
  });
}

async function createSampleImage(): Promise<File> {
  const canvas = document.createElement("canvas");
  canvas.width = 960;
  canvas.height = 640;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const grad = ctx.createLinearGradient(0, 0, 960, 640);
    grad.addColorStop(0, "#ff7a45");
    grad.addColorStop(0.55, "#2e8f96");
    grad.addColorStop(1, "#1d1c1a");
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, 960, 640);
    ctx.fillStyle = "rgba(255,255,255,0.16)";
    ctx.beginPath();
    ctx.arc(280, 260, 170, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#fcfbf8";
    ctx.font = "700 44px system-ui, sans-serif";
    ctx.fillText("ToolKit sample", 64, 540);
  }
  const blob = await new Promise<Blob>((resolve, reject) => {
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("Could not create sample image."))), "image/png");
  });
  return new File([blob], "sample-photo.png", { type: "image/png" });
}

function formatFromSourceFile(file: File | undefined): string | undefined {
  if (!file) return undefined;
  const type = file.type.toLowerCase();
  if (type.includes("png")) return "png";
  if (type.includes("jpeg") || type.includes("jpg")) return "jpeg";
  if (type.includes("webp")) return "webp";
  if (type.includes("avif")) return "avif";
  const ext = file.name.split(".").pop()?.toLowerCase();
  if (ext === "png" || ext === "webp" || ext === "avif") return ext;
  if (ext === "jpg" || ext === "jpeg") return "jpeg";
  return undefined;
}

function resolveInitialFormat(spec: FeatureSurfaceProps["spec"], options: Record<string, unknown> | undefined, sourceFile?: File): string {
  const raw = String(options?.format ?? spec.preset?.format ?? "jpeg").toLowerCase();
  if (raw === "same") {
    if (spec.id === "image-optimizer") return "webp";
    return formatFromSourceFile(sourceFile) ?? "jpeg";
  }
  if (!["jpeg", "webp", "png", "avif"].includes(raw)) {
    return spec.id === "image-optimizer" ? "webp" : "jpeg";
  }
  return raw;
}

function resolveQualityPct(options: Record<string, unknown> | undefined): number {
  const raw = Number(options?.quality);
  if (!Number.isFinite(raw) || raw <= 0) return 80;
  return raw <= 1 ? Math.round(raw * 100) : Math.min(100, Math.max(1, Math.round(raw)));
}

function ImageCompressSurface({ spec, input, result, status, progress, error, setInput, run, cancel, download, copy, t: translate }: FeatureSurfaceProps) {
  const t: Translate = translate ?? englishT;
  const fileRef = useRef<HTMLInputElement>(null);
  const isBatch = spec.multiple || spec.id === "batch-compress" || Boolean(spec.preset?.batch);
  const [qualityPct, setQualityPct] = useState<number>(() => resolveQualityPct(input.options));
  const [format, setFormat] = useState<string>(() => resolveInitialFormat(spec, input.options, input.files?.[0]));
  // True once the user picks a format explicitly. Until then, "same as
  // source" follows the selected file (see the derive effect below).
  const [formatTouched, setFormatTouched] = useState(false);
  const sameForRef = useRef("");
  const [sourceDims, setSourceDims] = useState<Record<string, ImageDims>>({});
  const [outputDims, setOutputDims] = useState<ImageDims | null>(null);
  const [copied, setCopied] = useState(false);
  // null = probe pending, true = this browser encodes AVIF, false = it does not.
  const [avifOk, setAvifOk] = useState<boolean | null>(null);
  const [webpOk, setWebpOk] = useState<boolean | null>(null);
  // True when AVIF was moved to JPEG because this browser cannot encode AVIF. Drives the notice.
  const [avifFellBack, setAvifFellBack] = useState(false);

  const files = input.files ?? [];

  // Normalize quality scale (1..100 UI -> 0.01..1.00 encoder) and default format on mount / spec change.
  useEffect(() => {
    const pct = resolveQualityPct(input.options);
    const fmt = resolveInitialFormat(spec, input.options, input.files?.[0]);
    setQualityPct(pct);
    setFormat(fmt);
    const currentQ = Number(input.options?.quality);
    const currentFmt = String(input.options?.format ?? "");
    // image-optimizer must write WebP. Without a fallback, an unsupported WebP encode fails instead of writing JPEG.
    const strictWebp = spec.id === "image-optimizer";
    if (currentQ !== Number((pct / 100).toFixed(2)) || currentFmt !== fmt || (strictWebp && input.options?.allowFallback !== false)) {
      setInput({
        options: {
          ...(input.options ?? {}),
          quality: Number((pct / 100).toFixed(2)),
          format: fmt,
          batch: isBatch || undefined,
          allowFallback: strictWebp ? false : input.options?.allowFallback,
        },
      });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [spec.id]);

  useEffect(() => {
    let active = true;
    if (!files.length) {
      setSourceDims({});
      return;
    }
    void Promise.all(files.slice(0, 12).map(async (f) => [f.name + f.size, await readImageDims(f)] as const)).then((entries) => {
      if (!active) return;
      const next: Record<string, ImageDims> = {};
      for (const [k, v] of entries) if (v) next[k] = v;
      setSourceDims(next);
    });
    return () => { active = false; };
  }, [files]);

  const previewUrl = useMemo(() => {
    const outBlob = result?.files?.[0]?.blob;
    const data = result?.preview?.data;
    const blob = data instanceof Blob ? data : outBlob && outBlob.type.startsWith("image/") ? outBlob : null;
    return blob ? URL.createObjectURL(blob) : "";
  }, [result]);

  useEffect(() => () => { if (previewUrl) URL.revokeObjectURL(previewUrl); }, [previewUrl]);

  useEffect(() => {
    let active = true;
    const outBlob = result?.files?.[0]?.blob;
    if (!outBlob || !outBlob.type.startsWith("image/")) {
      setOutputDims(null);
      return;
    }
    void readImageDims(outBlob).then((dims) => {
      if (active) setOutputDims(dims);
    });
    return () => { active = false; };
  }, [result]);

  const updateControls = useCallback((nextPct: number, nextFormat: string) => {
    const clamped = Math.max(1, Math.min(100, Math.round(nextPct)));
    setQualityPct(clamped);
    setFormat(nextFormat);
    setInput({
      options: {
        ...(input.options ?? {}),
        quality: Number((clamped / 100).toFixed(2)),
        format: nextFormat,
        batch: isBatch || undefined,
      },
    });
  }, [input.options, isBatch, setInput]);

  // "Same as source" follows each newly selected file until the user picks
  // a format explicitly. The ref guard derives once per file identity.
  useEffect(() => {
    const first = files[0];
    // Image Optimizer is strict WebP. Source derivation must not override it.
    if (formatTouched || !first || spec.id === "image-optimizer") return;
    const key = `${first.name}:${first.size}`;
    if (sameForRef.current === key) return;
    sameForRef.current = key;
    const derived = formatFromSourceFile(first);
    if (derived && derived !== format) updateControls(qualityPct, derived);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [files, formatTouched]);

  useEffect(() => {
    let active = true;
    void canEncode("avif").then((ok) => {
      if (active) setAvifOk(ok);
    });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    let active = true;
    void canEncode("webp").then((ok) => {
      if (active) setWebpOk(ok);
    });
    return () => { active = false; };
  }, []);

  // A saved or preset AVIF choice moves to JPEG when this browser cannot encode AVIF. The notice says so.
  useEffect(() => {
    const resolved = resolveAvifFormat(format, avifOk);
    if (!resolved.fellBack) return;
    setAvifFellBack(true);
    updateControls(qualityPct, resolved.format);
  }, [avifOk, format, qualityPct, updateControls]);

  const addFiles = (incoming: File[]) => {
    const imageFiles = incoming.filter((f) => f.type.startsWith("image/") || /\.(png|jpe?g|webp|avif|gif|bmp|svg)$/i.test(f.name));
    if (!imageFiles.length) return;
    const nextFiles = isBatch ? [...files, ...imageFiles] : [imageFiles[0]];
    setInput({ files: nextFiles });
    // If format was still default and single image is PNG/WebP, keep user choice; don't surprise them.
  };

  const loadSample = async () => {
    const sample = await createSampleImage();
    setInput({ files: [sample] });
  };

  const resetAll = () => {
    setFormatTouched(false);
    sameForRef.current = "";
    setInput({ files: [] });
    updateControls(spec.id === "image-optimizer" ? 82 : 80, spec.id === "image-optimizer" ? "webp" : "jpeg");
  };

  const totalOriginalBytes = files.reduce((sum, f) => sum + f.size, 0);
  const outputFile = result?.files?.[0];
  const outputBytes = outputFile?.blob.size ?? 0;
  const savedPct = totalOriginalBytes > 0 && outputBytes > 0 ? Math.round((1 - outputBytes / totalOriginalBytes) * 100) : 0;
  const keptOriginal = outputBytes > 0 && Number(result?.metadata?.percentOfOriginal ?? 0) >= 100;
  const outputFormat = String(result?.metadata?.format ?? format).toUpperCase();
  const firstDims = files[0] ? sourceDims[files[0].name + files[0].size] : undefined;
  const changeLabel = keptOriginal
    ? t("image.compress.keptOriginal")
    : savedPct >= 0
      ? t("image.compress.smaller", { percent: savedPct })
      : t("image.compress.larger", { percent: Math.abs(savedPct) });

  const summaryText = outputFile
    ? `${t("image.compress.summary", { name: outputFile.name, before: formatBytes(totalOriginalBytes), after: formatBytes(outputBytes), change: changeLabel })}${outputDims ? ` · ${outputDims.width}×${outputDims.height}` : ""}`
    : "";

  const handleCopy = () => {
    if (!summaryText) return;
    copy(summaryText);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1600);
  };

  return (
    <section className="feature-surface image-compress" aria-label={t("image.compress.label")}>
      <div className="generic-surface">
        <div className="pane pane--input">
          <input
            ref={fileRef}
            type="file"
            accept="image/*"
            multiple={isBatch}
            className="sr-only"
            aria-label={t("image.compress.chooseAria")}
            onChange={(e) => {
              addFiles(Array.from(e.target.files ?? []));
              e.target.value = "";
            }}
          />

          <div className="pane__head">
            <div>
              <span className="micro">{t("image.compress.eyebrow")}</span>
              <strong>{isBatch ? t("image.compress.batchTitle") : spec.name}</strong>
            </div>
            <span className="chip tnum">{qualityPct}% · {format.toUpperCase()}</span>
          </div>

          <div
            className="dropzone card"
            onDragOver={(e) => e.preventDefault()}
            onDrop={(e) => {
              e.preventDefault();
              addFiles(Array.from(e.dataTransfer.files));
            }}
          >
            <Upload size={22} />
            <strong>
              {files.length
                ? files.length === 1
                  ? t("image.compress.readyOne", { size: formatBytes(totalOriginalBytes) })
                  : t("image.compress.readyMany", { count: files.length, size: formatBytes(totalOriginalBytes) })
                : isBatch ? t("image.compress.dropBatch") : t("image.compress.dropOne")}
            </strong>
            <span className="muted">{t("image.compress.formats")}</span>
            <div className="dropzone__actions">
              <button type="button" className="btn btn--quiet btn--sm" onClick={() => fileRef.current?.click()}>
                <FileImage size={14} /> {t(isBatch ? "image.compress.chooseBatch" : "image.compress.chooseOne")}
              </button>
              <button type="button" className="btn btn--quiet btn--sm" onClick={() => void loadSample()}>
                <Sparkles size={14} /> {t("image.compress.sample")}
              </button>
              {files.length > 0 && (
                <button type="button" className="btn btn--quiet btn--sm" onClick={resetAll}>
                  <X size={14} /> {t("action.clear")}
                </button>
              )}
            </div>
            {files.length > 0 && (
              <ul className="file-list">
                {files.slice(0, 6).map((f, i) => {
                  const d = sourceDims[f.name + f.size];
                  return (
                    <li key={`${f.name}-${i}`}>
                      <span className="file-list__ext micro">{f.type.split("/")[1]?.toUpperCase() || "IMG"}</span>
                      <span>{f.name}</span>
                      <span className="muted tnum">
                        {d ? `${d.width}×${d.height} · ` : ""}{formatBytes(f.size)}
                      </span>
                    </li>
                  );
                })}
                {files.length > 6 && <li className="muted">{t("image.compress.moreImages", { count: files.length - 6 })}</li>}
              </ul>
            )}
          </div>

          <div style={{ display: "grid", gap: 12, marginTop: 14 }}>
            <div style={{ display: "grid", gridTemplateColumns: "1fr 140px", gap: 12, alignItems: "end" }}>
              <label className="option-field">
                <span className="option-label" style={{ display: "flex", justifyContent: "space-between" }}>
                  <span>{t("image.compress.quality")}</span>
                  <span className="micro tnum">{qualityPct}%</span>
                </span>
                <input
                  type="range"
                  min={1}
                  max={100}
                  step={1}
                  value={qualityPct}
                  disabled={format === "png"}
                  onChange={(e) => updateControls(Number(e.target.value), format)}
                />
              </label>

              <label className="option-field">
                <span className="option-label">{t("image.compress.format")}</span>
                <select
                  className="field"
                  value={format}
                  onChange={(e) => {
                    setAvifFellBack(false);
                    setFormatTouched(true);
                    updateControls(qualityPct, e.target.value);
                  }}
                >
                  <option value="jpeg">JPEG</option>
                  {(webpOk === true || format === "webp") && <option value="webp">WebP</option>}
                  <option value="png">PNG</option>
                  {(avifOk === true || format === "avif") && <option value="avif">AVIF</option>}
                </select>
              </label>
            </div>

            <label className="option-field">
              <span className="option-label">{t("image.compress.longestSide")}</span>
              <input
                type="number"
                className="field"
                min={1}
                placeholder={t("image.compress.originalPlaceholder")}
                value={input.options?.maxDimension === undefined ? "" : String(input.options.maxDimension)}
                onChange={(e) => setInput({ options: { ...(input.options ?? {}), maxDimension: e.target.value === "" ? undefined : Number(e.target.value) } })}
              />
            </label>

            {format === "png" && (
              <p className="micro">{t("image.compress.pngNote")}</p>
            )}
            {format === "avif" && (
              <p className="micro">{t("image.compress.avifNote")}</p>
            )}
            {avifFellBack && (
              <p className="output-notice" role="status" data-qa="avif-fallback-notice">{t("image.compress.avifFallback")}</p>
            )}
          </div>

          <div className="pane__actions">
            {status === "running" ? (
              <button type="button" className="btn btn--quiet" onClick={cancel}>
                <Square size={14} /> {t("action.cancel")}
              </button>
            ) : (
              <button type="button" className="btn btn--primary" disabled={!files.length} onClick={run}>
                {t("image.compress.compress")}
              </button>
            )}
            <button type="button" className="btn btn--quiet btn--sm" onClick={resetAll} title={t("image.compress.resetTitle")}>
              <RotateCcw size={14} /> {t("action.reset")}
            </button>
          </div>

          {status === "running" && (
            <div className="workspace-progress">
              <div className="progress-track">
                <div className="progress-fill" style={{ width: `${Math.max(5, progress)}%` }} />
              </div>
              <span className="micro tnum">{t("image.compress.compressing", { percent: Math.round(progress) })}</span>
            </div>
          )}
        </div>

        <div className="pane pane--output" aria-live="polite">
          <div className="pane__head">
            <div>
              <span className="micro">{t("tool.output")}</span>
              <strong>{outputFile ? (isBatch || files.length > 1 ? t("image.compress.archiveReady") : t("image.compress.compressedImage")) : t("image.compress.waiting")}</strong>
            </div>
            {outputFile && (
              <span className="chip tnum" style={{ color: savedPct > 0 ? "var(--success-ink)" : undefined }}>
                {changeLabel}
              </span>
            )}
          </div>

          {error ? (
            <div className="output-error card">
              <strong>{t("image.compress.stopped")}</strong>
              <p className="muted">{error}</p>
              <button type="button" className="btn btn--quiet btn--sm" onClick={run}>{t("action.tryAgain")}</button>
            </div>
          ) : result ? (
            <>
              <div className="output-actions">
                <button type="button" className="btn btn--quiet btn--sm" onClick={handleCopy}>
                  {copied ? <Check size={14} /> : <Copy size={14} />} {copied ? t("tool.copied") : t("image.compress.copyStats")}
                </button>
                {(result.files ?? []).map((f, idx) => (
                  <button key={f.name} type="button" className="btn btn--primary btn--sm" onClick={() => download(idx)}>
                    <Download size={14} /> {t("action.download")} {f.name}
                  </button>
                ))}
              </div>

              {result.notice && <p className="output-notice">{result.notice}</p>}

              {previewUrl ? (
                <div className="preview preview--image">
                  <img src={previewUrl} alt={t("image.compress.resultAlt")} />
                </div>
              ) : (
                <div className="preview preview--mixed">
                  {(result.files ?? []).map((f, idx) => (
                    <div key={f.name} className="preview-file">
                      <span className="micro">ZIP</span>
                      <span>{f.name}</span>
                      <span className="muted tnum" style={{ marginLeft: "auto" }}>{formatBytes(f.blob.size)}</span>
                      <button type="button" className="btn btn--quiet btn--sm" onClick={() => download(idx)}>
                        <Download size={13} /> {t("action.save")}
                      </button>
                    </div>
                  ))}
                </div>
              )}

              <dl className="metadata-grid">
                <div>
                  <dt className="micro">{t("image.compress.originalSize")}</dt>
                  <dd className="tnum">{formatBytes(totalOriginalBytes)}</dd>
                </div>
                <div>
                  <dt className="micro">{t("image.compress.compressedSize")}</dt>
                  <dd className="tnum">{formatBytes(outputBytes)}</dd>
                </div>
                {(firstDims || outputDims) && (
                  <div>
                    <dt className="micro">{t("image.compress.dimensions")}</dt>
                    <dd className="tnum">
                      {firstDims ? `${firstDims.width}×${firstDims.height}` : "—"}
                      {outputDims ? ` → ${outputDims.width}×${outputDims.height}` : ""}
                    </dd>
                  </div>
                )}
                <div>
                  <dt className="micro">{t("image.compress.settings")}</dt>
                  <dd className="tnum">{outputFormat} · {qualityPct}%</dd>
                </div>
              </dl>
            </>
          ) : (
            <div className="pane__placeholder">
              <span className="empty-glyph"><FileImage size={20} /></span>
              <strong>{t("image.compress.readyTitle")}</strong>
              <p className="muted">{t("image.compress.readyBody")}</p>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

(ImageCompressSurface as FeatureSurface).managesOptions = true;
export default ImageCompressSurface;
