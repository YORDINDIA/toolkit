import { useEffect, useMemo, useRef, useState } from "react";
import { ArrowLeftRight, Download, FileImage, Sparkles, Square, Upload, X } from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

async function makeSamplePair(): Promise<[File, File]> {
  const render = (variant: "a" | "b") => new Promise<File>((resolve, reject) => {
    const canvas = document.createElement("canvas");
    canvas.width = 720;
    canvas.height = 480;
    const ctx = canvas.getContext("2d");
    if (ctx) {
      const grad = ctx.createLinearGradient(0, 0, 720, 480);
      grad.addColorStop(0, variant === "a" ? "#2e8f96" : "#ff5a1f");
      grad.addColorStop(1, "#1d1c1a");
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, 720, 480);
      ctx.fillStyle = "#fcfbf8";
      ctx.font = "700 42px system-ui, sans-serif";
      ctx.fillText(variant === "a" ? "Original A" : "Edited B", 56, 240);
      if (variant === "b") {
        ctx.fillStyle = "#ffd166";
        ctx.beginPath();
        ctx.arc(540, 240, 72, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    canvas.toBlob((blob) => {
      if (!blob) reject(new Error("Could not create sample."));
      else resolve(new File([blob], `sample-${variant}.png`, { type: "image/png" }));
    }, "image/png");
  });
  return [await render("a"), await render("b")];
}

function ImageCompareSurface({ input, result, status, error, setInput, run, cancel, download, t: translate }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const fileARef = useRef<HTMLInputElement>(null);
  const fileBRef = useRef<HTMLInputElement>(null);
  const [mode, setMode] = useState<string>(() => String(input.options?.mode ?? "slider"));
  const [position, setPosition] = useState(50);
  const [gain, setGain] = useState<number>(() => Number(input.options?.gain ?? 3));

  const files = input.files ?? [];
  const fileA = files[0];
  const fileB = files[1];

  const previewUrl = useMemo(() => {
    const data = result?.preview?.data;
    const blob = data instanceof Blob ? data : result?.files?.[0]?.blob;
    return blob ? URL.createObjectURL(blob) : "";
  }, [result]);

  const urlA = useMemo(() => (fileA ? URL.createObjectURL(fileA) : ""), [fileA]);
  const urlB = useMemo(() => (fileB ? URL.createObjectURL(fileB) : ""), [fileB]);

  useEffect(() => () => {
    if (previewUrl) URL.revokeObjectURL(previewUrl);
    if (urlA) URL.revokeObjectURL(urlA);
    if (urlB) URL.revokeObjectURL(urlB);
  }, [previewUrl, urlA, urlB]);

  const setSlot = (slot: 0 | 1, incoming: File[]) => {
    if (!incoming.length) return;
    if (incoming.length >= 2) {
      setInput({ files: incoming.slice(0, 2) });
      return;
    }
    const next = [...files];
    next[slot] = incoming[0];
    setInput({ files: next.filter(Boolean).slice(0, 2) });
  };

  const selectMode = (nextMode: string) => {
    setMode(nextMode);
    setInput({ options: { ...(input.options ?? {}), mode: nextMode, gain } });
  };

  const swap = () => {
    if (!fileA || !fileB) return;
    setInput({ files: [fileB, fileA] });
  };

  const loadSample = async () => {
    const pair = await makeSamplePair();
    setInput({ files: pair });
  };

  return (
    <section className="feature-surface image-compare" aria-label={t("image.compare.label")}>
      <input ref={fileARef} type="file" accept="image/*" className="sr-only" aria-label={t("image.compare.chooseA")}
        onChange={(e) => { setSlot(0, Array.from(e.target.files ?? [])); e.target.value = ""; }} />
      <input ref={fileBRef} type="file" accept="image/*" className="sr-only" aria-label={t("image.compare.chooseB")}
        onChange={(e) => { setSlot(1, Array.from(e.target.files ?? [])); e.target.value = ""; }} />

      {/* Dual Dropzones */}
      <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit, minmax(240px, 1fr))", gap: 12 }}>
        <div
          className="dropzone card"
          style={{ minHeight: 132, padding: 14 }}
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => { e.preventDefault(); setSlot(0, Array.from(e.dataTransfer.files)); }}
        >
          <FileImage size={18} />
          <strong>{t("image.compare.imageA")} {fileA ? `· ${fileA.name}` : t("image.compare.before")}</strong>
          <div className="dropzone__actions" style={{ marginTop: 6 }}>
            <button type="button" className="btn btn--quiet btn--sm" onClick={() => fileARef.current?.click()}>
              <Upload size={13} /> {fileA ? t("image.compare.changeA") : t("image.compare.pickA")}
            </button>
          </div>
        </div>

        <div
          className="dropzone card"
          style={{ minHeight: 132, padding: 14 }}
          onDragOver={(e) => e.preventDefault()}
          onDrop={(e) => { e.preventDefault(); setSlot(1, Array.from(e.dataTransfer.files)); }}
        >
          <FileImage size={18} />
          <strong>{t("image.compare.imageB")} {fileB ? `· ${fileB.name}` : t("image.compare.after")}</strong>
          <div className="dropzone__actions" style={{ marginTop: 6 }}>
            <button type="button" className="btn btn--quiet btn--sm" onClick={() => fileBRef.current?.click()}>
              <Upload size={13} /> {fileB ? t("image.compare.changeB") : t("image.compare.pickB")}
            </button>
          </div>
        </div>
      </div>

      {/* Controls Bar */}
      <div className="pane" style={{ minHeight: "auto", padding: "14px 16px" }}>
        <div className="pane__actions" style={{ marginTop: 0 }}>
          <div className="pane__tabs" style={{ marginBottom: 0, minWidth: 220 }}>
            <button type="button" className={mode === "slider" ? "is-active" : ""} onClick={() => selectMode("slider")}>
              {t("image.compare.slider")}
            </button>
            <button type="button" className={mode === "difference" ? "is-active" : ""} onClick={() => selectMode("difference")}>
              {t("image.compare.difference")}
            </button>
          </div>

          {mode === "slider" ? (
            <label style={{ display: "inline-flex", alignItems: "center", gap: 8, minWidth: 200 }}>
              <span className="micro">{t("image.compare.split")}</span>
              <input type="range" min={0} max={100} value={position} onChange={(e) => setPosition(Number(e.target.value))} />
              <span className="micro tnum">{position}%</span>
            </label>
          ) : (
            <label style={{ display: "inline-flex", alignItems: "center", gap: 8, minWidth: 180 }}>
              <span className="micro">{t("image.compare.gain")}</span>
              <input
                type="range"
                min={1}
                max={10}
                value={gain}
                onChange={(e) => {
                  const g = Number(e.target.value);
                  setGain(g);
                  setInput({ options: { ...(input.options ?? {}), mode, gain: g } });
                }}
              />
              <span className="micro tnum">{gain}×</span>
            </label>
          )}

          <button type="button" className="btn btn--quiet btn--sm" onClick={() => void loadSample()}>
            <Sparkles size={13} /> {t("image.compare.samplePair")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" disabled={!fileA || !fileB} onClick={swap}>
            <ArrowLeftRight size={13} /> {t("image.compare.swap")}
          </button>
          {files.length > 0 && (
            <button type="button" className="btn btn--quiet btn--sm" onClick={() => setInput({ files: [] })}>
              <X size={13} /> {t("action.clear")}
            </button>
          )}

          <span style={{ marginLeft: "auto", display: "inline-flex", gap: 8 }}>
            {status === "running" ? (
              <button type="button" className="btn btn--quiet btn--sm" onClick={cancel}>
                <Square size={14} /> {t("action.cancel")}
              </button>
            ) : (
              <button type="button" className="btn btn--primary btn--sm" disabled={!fileA || !fileB} onClick={run}>
                {t("image.compare.compare")}
              </button>
            )}
            {result?.files?.[0] && (
              <button type="button" className="btn btn--quiet btn--sm" onClick={() => download(0)}>
                <Download size={14} /> {t("action.download")}
              </button>
            )}
          </span>
        </div>
      </div>

      {error && (
        <div className="output-error card">
          <strong>{t("image.compare.error")}</strong>
          <p className="muted">{error}</p>
        </div>
      )}

      {/* Stage */}
      <div className="feature-surface__stage" style={{ minHeight: 340, padding: 16 }}>
        {urlA && urlB && mode === "slider" ? (
          <div style={{ position: "relative", width: "100%", maxWidth: 760, aspectRatio: "3 / 2", userSelect: "none" }}>
            <img
              src={urlA}
              alt={t("image.compare.imageA")}
              style={{ position: "absolute", inset: 0, width: "100%", height: "100%", objectFit: "contain", borderRadius: 8 }}
            />
            <img
              src={urlB}
              alt={t("image.compare.imageB")}
              style={{
                position: "absolute",
                inset: 0,
                width: "100%",
                height: "100%",
                objectFit: "contain",
                borderRadius: 8,
                clipPath: `inset(0 ${100 - position}% 0 0)`,
              }}
            />
            <div
              aria-hidden="true"
              style={{
                position: "absolute",
                top: 0,
                bottom: 0,
                left: `${position}%`,
                width: 2,
                background: "var(--primary)",
                boxShadow: "0 0 0 1px rgba(0,0,0,0.35)",
                pointerEvents: "none",
              }}
            />
          </div>
        ) : previewUrl ? (
          <img src={previewUrl} alt={t("image.compare.diffAlt")} style={{ borderRadius: 8 }} />
        ) : (
          <div className="pane__placeholder">
            <span className="empty-glyph"><FileImage size={20} /></span>
            <strong>{fileA && fileB ? t("image.compare.clickCompare") : t("image.compare.pickTwo")}</strong>
            <p className="muted">{t("image.compare.emptyHint")}</p>
          </div>
        )}
      </div>
    </section>
  );
}

(ImageCompareSurface as FeatureSurface).managesOptions = true;
export default ImageCompareSurface;
