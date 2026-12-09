import { useEffect, useMemo, useState } from "react";
import { Check, Copy, Download, Plus, RotateCcw, Sparkles, Trash2 } from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import {
  blobCss, borderRadius, boxShadow, buttonCss, fluidClamp, glassCss,
  neoBrutalCss, neoCss, spacingScale, textShadow, typeScale, type ShadowLayer,
} from "./helpers/css";
import { t as coreT } from "../../core/i18n";

const MODES = [
  "css-shadow",
  "border-radius",
  "type-scale",
  "spacing-calculator",
  "text-shadow-generator",
  "glassmorphism-generator",
  "neumorphism-generator",
  "neo-brutalism-generator",
  "css-button-generator",
  "css-blob-generator",
  "responsive-font-calculator",
] as const;

type CssMode = (typeof MODES)[number];

const DEFAULT_BOX_LAYERS: ShadowLayer[] = [
  { x: 0, y: 12, blur: 32, spread: -8, color: "rgba(18,24,38,0.28)", inset: false },
];

const DEFAULT_TEXT_LAYERS: ShadowLayer[] = [
  { x: 2, y: 3, blur: 0, color: "#111827" },
  { x: 5, y: 7, blur: 12, color: "rgba(0,0,0,0.35)" },
];

function CssShadowSurface({ spec, input, result, status, error, setInput, run, copy, t: translate }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (input.options ?? {}) as Record<string, unknown>;
  const modeRaw = String(opts.mode ?? spec.preset?.mode ?? "css-shadow");
  const mode: CssMode = (MODES as readonly string[]).includes(modeRaw) ? (modeRaw as CssMode) : "css-shadow";

  const [boxLayers, setBoxLayers] = useState<ShadowLayer[]>(DEFAULT_BOX_LAYERS);
  const [textLayers, setTextLayers] = useState<ShadowLayer[]>(DEFAULT_TEXT_LAYERS);
  const [corners, setCorners] = useState({ tl: 16, tr: 16, br: 16, bl: 16, unit: "px" });
  const [scaleOpts, setScaleOpts] = useState({ base: 16, ratio: 1.25, steps: 8 });
  const [spaceOpts, setSpaceOpts] = useState({ base: 8, steps: 8 });
  const [glassOpts, setGlassOpts] = useState({ blur: 16, opacity: 0.2, radius: 20, borderColor: "rgba(255, 255, 255, 0.35)", background: "" });
  const [neoOpts, setNeoOpts] = useState({ shape: "flat", background: "#e8eef5", size: 14, radius: 18 });
  const [brutalOpts, setBrutalOpts] = useState({ border: 3, offset: 6, radius: 4, background: "#fffdf6", borderColor: "#111111", shadowColor: "#111111" });
  const [btnOpts, setBtnOpts] = useState({ variant: "solid", background: "#155e75", color: "#ffffff", radius: 10, paddingY: 12, paddingX: 22, border: 1, borderColor: "#155e75" });
  const [blobOpts, setBlobOpts] = useState({ seed: 1, points: 8 });
  const [fluidOpts, setFluidOpts] = useState({ minPx: 16, maxPx: 40, minVw: 360, maxVw: 1200, previewVw: 760 });
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    let patch: Record<string, unknown> = { mode };
    if (mode === "css-shadow") patch = { mode, layers: boxLayers };
    else if (mode === "text-shadow-generator") patch = { mode, layers: textLayers };
    else if (mode === "border-radius") patch = { mode, ...corners };
    else if (mode === "type-scale") patch = { mode, ...scaleOpts };
    else if (mode === "spacing-calculator") patch = { mode, ...spaceOpts };
    else if (mode === "glassmorphism-generator") patch = { mode, ...glassOpts };
    else if (mode === "neumorphism-generator") patch = { mode, ...neoOpts };
    else if (mode === "neo-brutalism-generator") patch = { mode, ...brutalOpts };
    else if (mode === "css-button-generator") patch = { mode, ...btnOpts };
    else if (mode === "css-blob-generator") patch = { mode, ...blobOpts };
    else if (mode === "responsive-font-calculator") patch = { mode, ...fluidOpts };
    setInput({ options: patch });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, boxLayers, textLayers, corners, scaleOpts, spaceOpts, glassOpts, neoOpts, brutalOpts, btnOpts, blobOpts, fluidOpts]);

  const liveCss = useMemo(() => {
    try {
      switch (mode) {
        case "css-shadow":
          return `box-shadow: ${boxShadow(boxLayers)};`;
        case "text-shadow-generator":
          return `text-shadow: ${textShadow(textLayers)};`;
        case "border-radius":
          return `border-radius: ${borderRadius(corners, corners.unit)};`;
        case "type-scale":
          return typeScale(scaleOpts.base, scaleOpts.ratio, scaleOpts.steps).map((s) => `--step-${s.step}: ${s.css}; /* ${s.px}px */`).join("\n");
        case "spacing-calculator":
          return spacingScale(spaceOpts.base, spaceOpts.steps).map((v, i) => `--space-${i + 1}: ${v};`).join("\n");
        case "glassmorphism-generator":
          return glassCss({ ...glassOpts, background: glassOpts.background || undefined });
        case "neumorphism-generator":
          return neoCss({ ...neoOpts, mode: neoOpts.shape });
        case "neo-brutalism-generator":
          return neoBrutalCss(brutalOpts);
        case "css-button-generator":
          return buttonCss(btnOpts.variant, btnOpts);
        case "css-blob-generator":
          return blobCss(blobOpts.seed, blobOpts.points);
        case "responsive-font-calculator": {
          const r = fluidClamp(fluidOpts.minPx, fluidOpts.maxPx, fluidOpts.minVw, fluidOpts.maxVw);
          return `font-size: ${r.clamp};\n/* ${r.calc} */`;
        }
      }
    } catch (e) {
      return `/* ${e instanceof Error ? e.message : "Adjust inputs"} */`;
    }
  }, [mode, boxLayers, textLayers, corners, scaleOpts, spaceOpts, glassOpts, neoOpts, brutalOpts, btnOpts, blobOpts, fluidOpts]);

  const fluidPreviewPx = useMemo(() => {
    const { minPx, maxPx, minVw, maxVw, previewVw } = fluidOpts;
    if (maxVw <= minVw) return minPx;
    const frac = Math.max(0, Math.min(1, (previewVw - minVw) / (maxVw - minVw)));
    return Math.round((minPx + frac * (maxPx - minPx)) * 10) / 10;
  }, [fluidOpts]);

  const downloadCss = () => {
    const url = URL.createObjectURL(new Blob([liveCss], { type: "text/plain;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `${spec.id}.txt`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  const handleCopy = () => {
    copy(liveCss);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1600);
  };

  const resetCurrent = () => {
    setBoxLayers(DEFAULT_BOX_LAYERS);
    setTextLayers(DEFAULT_TEXT_LAYERS);
    setCorners({ tl: 16, tr: 16, br: 16, bl: 16, unit: "px" });
    setScaleOpts({ base: 16, ratio: 1.25, steps: 8 });
    setSpaceOpts({ base: 8, steps: 8 });
    setGlassOpts({ blur: 16, opacity: 0.2, radius: 20, borderColor: "rgba(255, 255, 255, 0.35)", background: "" });
    setNeoOpts({ shape: "flat", background: "#e8eef5", size: 14, radius: 18 });
    setBrutalOpts({ border: 3, offset: 6, radius: 4, background: "#fffdf6", borderColor: "#111111", shadowColor: "#111111" });
    setBtnOpts({ variant: "solid", background: "#155e75", color: "#ffffff", radius: 10, paddingY: 12, paddingX: 22, border: 1, borderColor: "#155e75" });
    setBlobOpts({ seed: 1, points: 8 });
    setFluidOpts({ minPx: 16, maxPx: 40, minVw: 360, maxVw: 1200, previewVw: 760 });
  };

  return (
    <section className="feature-surface css-shadow-surface" aria-label={t("tool.css.studioAria")}>
      <div className="generic-surface">
        {/* Left: Controls */}
        <div className="pane pane--input" style={{ gap: 14 }}>
          <div className="pane__head" style={{ marginBottom: 0 }}>
            <div>
              <span className="micro">{t("tool.css.generatorTag")}</span>
              <strong>{spec.name}</strong>
            </div>
            <button type="button" className="btn btn--quiet btn--sm" onClick={resetCurrent}>
              <RotateCcw size={13} /> {t("action.reset")}
            </button>
          </div>

          {(mode === "css-shadow" || mode === "text-shadow-generator") && (() => {
            const isBox = mode === "css-shadow";
            const layers = isBox ? boxLayers : textLayers;
            const setLayers = isBox ? setBoxLayers : setTextLayers;
            return (
              <div style={{ display: "grid", gap: 10 }}>
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <span className="option-label">{t("tool.css.shadowLayers", { count: layers.length })}</span>
                  <button
                    type="button"
                    className="btn btn--quiet btn--sm"
                    onClick={() => setLayers([...layers, { x: 0, y: 16, blur: 32, spread: 0, color: "rgba(18,24,38,0.22)" }])}
                  >
                    <Plus size={13} /> {t("tool.css.addLayer")}
                  </button>
                </div>
                {layers.map((layer, idx) => (
                  <div key={idx} className="card" style={{ padding: 10, display: "grid", gap: 8, background: "var(--card-2)" }}>
                    <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                      <span className="micro">{t("tool.css.layerNum", { n: idx + 1 })}</span>
                      {layers.length > 1 && (
                        <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 24, padding: "0 8px" }}
                          onClick={() => setLayers(layers.filter((_, i) => i !== idx))}>
                          <Trash2 size={12} />
                        </button>
                      )}
                    </div>
                    <div style={{ display: "grid", gridTemplateColumns: isBox ? "repeat(4, 1fr)" : "repeat(3, 1fr)", gap: 8 }}>
                      <label className="option-field"><span className="micro">{t("tool.css.axisX")}</span><input type="number" className="field tnum" value={layer.x ?? 0} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, x: Number(e.target.value) } : l))} /></label>
                      <label className="option-field"><span className="micro">{t("tool.css.axisY")}</span><input type="number" className="field tnum" value={layer.y ?? 8} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, y: Number(e.target.value) } : l))} /></label>
                      <label className="option-field"><span className="micro">{t("tool.css.blur")}</span><input type="number" className="field tnum" min={0} value={layer.blur ?? 16} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, blur: Number(e.target.value) } : l))} /></label>
                      {isBox && <label className="option-field"><span className="micro">{t("tool.css.spread")}</span><input type="number" className="field tnum" value={layer.spread ?? 0} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, spread: Number(e.target.value) } : l))} /></label>}
                    </div>
                    <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
                      <input type="text" className="field" value={layer.color ?? "rgba(0,0,0,0.25)"} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, color: e.target.value } : l))} />
                      {isBox && (
                        <label className="check" style={{ whiteSpace: "nowrap" }}>
                          <input type="checkbox" checked={Boolean(layer.inset)} onChange={(e) => setLayers(layers.map((l, i) => i === idx ? { ...l, inset: e.target.checked } : l))} />
                          <span>{t("tool.css.inset")}</span>
                        </label>
                      )}
                    </div>
                  </div>
                ))}
              </div>
            );
          })()}

          {mode === "border-radius" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              {(["tl", "tr", "br", "bl"] as const).map((k) => (
                <label key={k} className="option-field">
                  <span className="option-label">{k.toUpperCase()} ({corners[k]}{corners.unit})</span>
                  <input type="range" min={0} max={120} value={corners[k]} onChange={(e) => setCorners({ ...corners, [k]: Number(e.target.value) })} />
                </label>
              ))}
              <label className="option-field">
                <span className="option-label">{t("tool.css.unit")}</span>
                <select className="field" value={corners.unit} onChange={(e) => setCorners({ ...corners, unit: e.target.value })}>
                  <option value="px">px</option>
                  <option value="rem">rem</option>
                  <option value="%">%</option>
                </select>
              </label>
            </div>
          )}

          {mode === "type-scale" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.basePx")}</span><input type="number" className="field tnum" min={8} max={48} value={scaleOpts.base} onChange={(e) => setScaleOpts({ ...scaleOpts, base: Number(e.target.value) || 16 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.ratio")}</span><input type="number" className="field tnum" min={1.05} max={2} step={0.01} value={scaleOpts.ratio} onChange={(e) => setScaleOpts({ ...scaleOpts, ratio: Number(e.target.value) || 1.25 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.steps")}</span><input type="number" className="field tnum" min={2} max={14} value={scaleOpts.steps} onChange={(e) => setScaleOpts({ ...scaleOpts, steps: Number(e.target.value) || 8 })} /></label>
            </div>
          )}

          {mode === "spacing-calculator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.baseUnitPx")}</span><input type="number" className="field tnum" min={1} max={64} value={spaceOpts.base} onChange={(e) => setSpaceOpts({ ...spaceOpts, base: Number(e.target.value) || 8 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.steps")}</span><input type="number" className="field tnum" min={2} max={16} value={spaceOpts.steps} onChange={(e) => setSpaceOpts({ ...spaceOpts, steps: Number(e.target.value) || 8 })} /></label>
            </div>
          )}

          {mode === "glassmorphism-generator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.blurPx", { value: glassOpts.blur })}</span><input type="range" min={0} max={40} value={glassOpts.blur} onChange={(e) => setGlassOpts({ ...glassOpts, blur: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.opacityValue", { value: glassOpts.opacity })}</span><input type="range" min={0.05} max={0.85} step={0.05} value={glassOpts.opacity} onChange={(e) => setGlassOpts({ ...glassOpts, opacity: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.radiusPx")}</span><input type="number" className="field tnum" min={0} max={80} value={glassOpts.radius} onChange={(e) => setGlassOpts({ ...glassOpts, radius: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.borderColor")}</span><input type="text" className="field" value={glassOpts.borderColor} onChange={(e) => setGlassOpts({ ...glassOpts, borderColor: e.target.value })} /></label>
            </div>
          )}

          {mode === "neumorphism-generator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field">
                <span className="option-label">{t("tool.css.surfaceShape")}</span>
                <select className="field" value={neoOpts.shape} onChange={(e) => setNeoOpts({ ...neoOpts, shape: e.target.value })}>
                  <option value="flat">{t("tool.css.shapeFlat")}</option>
                  <option value="concave">{t("tool.css.shapeConcave")}</option>
                  <option value="convex">{t("tool.css.shapeConvex")}</option>
                  <option value="pressed">{t("tool.css.shapePressed")}</option>
                </select>
              </label>
              <label className="option-field"><span className="option-label">{t("tool.css.background")}</span><input type="color" className="field" value={neoOpts.background} onChange={(e) => setNeoOpts({ ...neoOpts, background: e.target.value })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.distancePx", { value: neoOpts.size })}</span><input type="range" min={2} max={40} value={neoOpts.size} onChange={(e) => setNeoOpts({ ...neoOpts, size: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.radiusValuePx", { value: neoOpts.radius })}</span><input type="range" min={0} max={60} value={neoOpts.radius} onChange={(e) => setNeoOpts({ ...neoOpts, radius: Number(e.target.value) })} /></label>
            </div>
          )}

          {mode === "neo-brutalism-generator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.borderPx", { value: brutalOpts.border })}</span><input type="range" min={1} max={12} value={brutalOpts.border} onChange={(e) => setBrutalOpts({ ...brutalOpts, border: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.offsetPx", { value: brutalOpts.offset })}</span><input type="range" min={0} max={24} value={brutalOpts.offset} onChange={(e) => setBrutalOpts({ ...brutalOpts, offset: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.background")}</span><input type="color" className="field" value={brutalOpts.background} onChange={(e) => setBrutalOpts({ ...brutalOpts, background: e.target.value })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.shadowColor")}</span><input type="color" className="field" value={brutalOpts.shadowColor} onChange={(e) => setBrutalOpts({ ...brutalOpts, shadowColor: e.target.value })} /></label>
            </div>
          )}

          {mode === "css-button-generator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field">
                <span className="option-label">{t("tool.css.variant")}</span>
                <select className="field" value={btnOpts.variant} onChange={(e) => setBtnOpts({ ...btnOpts, variant: e.target.value })}>
                  <option value="solid">{t("tool.css.variantSolid")}</option>
                  <option value="outline">{t("tool.css.variantOutline")}</option>
                  <option value="soft">{t("tool.css.variantSoft")}</option>
                  <option value="neo-brutal">{t("tool.css.variantNeoBrutal")}</option>
                </select>
              </label>
              <label className="option-field"><span className="option-label">{t("tool.css.accent")}</span><input type="color" className="field" value={btnOpts.background} onChange={(e) => setBtnOpts({ ...btnOpts, background: e.target.value, borderColor: e.target.value })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.radiusValuePx", { value: btnOpts.radius })}</span><input type="range" min={0} max={50} value={btnOpts.radius} onChange={(e) => setBtnOpts({ ...btnOpts, radius: Number(e.target.value) })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.paddingXPx", { value: btnOpts.paddingX })}</span><input type="range" min={8} max={48} value={btnOpts.paddingX} onChange={(e) => setBtnOpts({ ...btnOpts, paddingX: Number(e.target.value) })} /></label>
            </div>
          )}

          {mode === "css-blob-generator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.seed")}</span><input type="number" className="field tnum" min={1} value={blobOpts.seed} onChange={(e) => setBlobOpts({ ...blobOpts, seed: Number(e.target.value) || 1 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.controlPoints")}</span><input type="number" className="field tnum" min={4} max={16} value={blobOpts.points} onChange={(e) => setBlobOpts({ ...blobOpts, points: Number(e.target.value) || 8 })} /></label>
            </div>
          )}

          {mode === "responsive-font-calculator" && (
            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.css.minFontPx")}</span><input type="number" className="field tnum" min={8} max={200} value={fluidOpts.minPx} onChange={(e) => setFluidOpts({ ...fluidOpts, minPx: Number(e.target.value) || 16 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.maxFontPx")}</span><input type="number" className="field tnum" min={10} max={300} value={fluidOpts.maxPx} onChange={(e) => setFluidOpts({ ...fluidOpts, maxPx: Number(e.target.value) || 36 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.minViewportPx")}</span><input type="number" className="field tnum" min={200} max={2000} value={fluidOpts.minVw} onChange={(e) => setFluidOpts({ ...fluidOpts, minVw: Number(e.target.value) || 360 })} /></label>
              <label className="option-field"><span className="option-label">{t("tool.css.maxViewportPx")}</span><input type="number" className="field tnum" min={300} max={4000} value={fluidOpts.maxVw} onChange={(e) => setFluidOpts({ ...fluidOpts, maxVw: Number(e.target.value) || 1200 })} /></label>
              <label className="option-field" style={{ gridColumn: "1 / -1" }}>
                <span className="option-label" style={{ display: "flex", justifyContent: "space-between" }}>
                  <span>{t("tool.css.testViewportWidth")}</span>
                  <span className="micro tnum">{fluidOpts.previewVw}px → {fluidPreviewPx}px</span>
                </span>
                <input type="range" min={280} max={1600} value={fluidOpts.previewVw} onChange={(e) => setFluidOpts({ ...fluidOpts, previewVw: Number(e.target.value) })} />
              </label>
            </div>
          )}

          <div className="pane__actions">
            <button type="button" className="btn btn--primary" disabled={status === "running"} onClick={run}>
              <Sparkles size={15} /> {t("tool.css.generate")}
            </button>
            <button type="button" className="btn btn--quiet btn--sm" onClick={handleCopy}>
              {copied ? <Check size={14} /> : <Copy size={14} />} {copied ? t("tool.css.copiedCss") : t("tool.css.copyCss")}
            </button>
            {result && spec.exports?.includes("txt") && (
              <button type="button" className="btn btn--quiet btn--sm" onClick={downloadCss}>
                <Download size={14} /> {t("tool.css.downloadCss")}
              </button>
            )}
          </div>
        </div>

        {/* Right: Live Stage + CSS Output */}
        <div className="pane pane--output" aria-live="polite">
          <div className="pane__head">
            <div>
              <span className="micro">{t("tool.css.livePreview")}</span>
              <strong>{mode.replace(/-/g, " ")}</strong>
            </div>
          </div>

          {error && (
            <div className="output-error card">
              <strong>{t("tool.css.errorTitle")}</strong>
              <p className="muted">{error}</p>
            </div>
          )}

          <div
            className="feature-surface__stage"
            style={{
              minHeight: 240,
              padding: 28,
              background: mode === "glassmorphism-generator"
                ? "linear-gradient(135deg, #ff5a1f 0%, #2e8f96 55%, #1d1c1a 100%)"
                : mode === "neumorphism-generator"
                  ? neoOpts.background
                  : "var(--inset)",
            }}
          >
            {mode === "css-shadow" && (
              <div style={{ width: 200, height: 120, borderRadius: 14, background: "var(--card)", display: "grid", placeItems: "center", fontWeight: 700, boxShadow: boxShadow(boxLayers) }}>
                {t("tool.css.sampleCard")}
              </div>
            )}
            {mode === "border-radius" && (
              <div style={{ width: 180, height: 120, background: "var(--primary)", color: "#1d1c1a", display: "grid", placeItems: "center", fontWeight: 700, borderRadius: borderRadius(corners, corners.unit) }}>
                {t("tool.css.radius")}
              </div>
            )}
            {mode === "text-shadow-generator" && (
              <div style={{ fontSize: 36, fontWeight: 800, color: "#fcfbf8", textShadow: textShadow(textLayers) }}>
                {t("tool.css.sampleText")}
              </div>
            )}
            {mode === "type-scale" && (
              <div style={{ display: "grid", gap: 6, width: "100%" }}>
                {typeScale(scaleOpts.base, scaleOpts.ratio, scaleOpts.steps).slice(-5).reverse().map((s) => (
                  <div key={s.step} style={{ fontSize: Math.min(44, s.px), lineHeight: 1.15, fontWeight: 600 }}>
                    {t("tool.css.typeStep", { step: s.step, px: s.px })}
                  </div>
                ))}
              </div>
            )}
            {mode === "spacing-calculator" && (
              <div style={{ display: "grid", gap: 8, width: "100%" }}>
                {spacingScale(spaceOpts.base, spaceOpts.steps).map((v, i) => (
                  <div key={i} style={{ display: "flex", alignItems: "center", gap: 10 }}>
                    <span className="micro tnum" style={{ width: 72 }}>--space-{i + 1}</span>
                    <div style={{ height: 12, width: v, maxWidth: "70%", background: "var(--local)", borderRadius: 4 }} />
                    <span className="micro tnum">{v}</span>
                  </div>
                ))}
              </div>
            )}
            {mode === "glassmorphism-generator" && (
              <div style={{
                width: 240,
                padding: 22,
                color: "#fff",
                background: glassOpts.background || `rgba(255,255,255,${glassOpts.opacity})`,
                backdropFilter: `blur(${glassOpts.blur}px) saturate(160%)`,
                border: `1px solid ${glassOpts.borderColor}`,
                borderRadius: glassOpts.radius,
                boxShadow: "0 12px 40px rgba(15,23,42,0.18)",
              }}>
                <strong>{t("tool.css.sampleGlass")}</strong>
                <p style={{ fontSize: 12, opacity: 0.9, marginTop: 4 }}>backdrop-filter: blur({glassOpts.blur}px)</p>
              </div>
            )}
            {mode === "neumorphism-generator" && (
              <div style={{
                width: 170,
                height: 110,
                display: "grid",
                placeItems: "center",
                fontWeight: 700,
                color: "#334155",
                background: neoOpts.background,
                borderRadius: neoOpts.radius,
                boxShadow: neoOpts.shape === "concave" || neoOpts.shape === "pressed"
                  ? `inset ${neoOpts.size}px ${neoOpts.size}px ${neoOpts.size * 2}px rgba(163,177,198,0.65), inset -${neoOpts.size}px -${neoOpts.size}px ${neoOpts.size * 2}px rgba(255,255,255,0.9)`
                  : `${neoOpts.size}px ${neoOpts.size}px ${neoOpts.size * 2}px rgba(163,177,198,0.65), -${neoOpts.size}px -${neoOpts.size}px ${neoOpts.size * 2}px rgba(255,255,255,0.9)`,
              }}>
                {t("tool.css.sampleSoft")}
              </div>
            )}
            {mode === "neo-brutalism-generator" && (
              <div style={{
                width: 210,
                padding: 20,
                color: "#111",
                fontWeight: 700,
                background: brutalOpts.background,
                border: `${brutalOpts.border}px solid ${brutalOpts.borderColor}`,
                borderRadius: brutalOpts.radius,
                boxShadow: `${brutalOpts.offset}px ${brutalOpts.offset}px 0 ${brutalOpts.shadowColor}`,
              }}>
                {t("tool.css.sampleBrutal")}
              </div>
            )}
            {mode === "css-button-generator" && (
              <button
                type="button"
                style={{
                  padding: `${btnOpts.paddingY}px ${btnOpts.paddingX}px`,
                  border: `${btnOpts.border}px solid ${btnOpts.borderColor}`,
                  borderRadius: btnOpts.radius,
                  background: btnOpts.variant === "outline" ? "transparent" : btnOpts.variant === "soft" ? `${btnOpts.background}22` : btnOpts.background,
                  color: btnOpts.variant === "outline" || btnOpts.variant === "soft" ? btnOpts.background : btnOpts.color,
                  boxShadow: btnOpts.variant === "neo-brutal" ? "5px 5px 0 #111" : undefined,
                  fontWeight: 700,
                }}
              >
                {t("tool.css.sampleButton")}
              </button>
            )}
            {mode === "css-blob-generator" && (
              <div
                style={{
                  width: 170,
                  height: 170,
                  background: "linear-gradient(135deg, var(--primary), var(--local))",
                  borderRadius: blobCss(blobOpts.seed, blobOpts.points).split("\n")[0].replace("border-radius:", "").replace(";", "").trim(),
                }}
              />
            )}
            {mode === "responsive-font-calculator" && (
              <div style={{ fontSize: fluidPreviewPx, fontWeight: 700, lineHeight: 1.15, textAlign: "center" }}>
                {t("tool.css.sampleFluid", { px: fluidPreviewPx })}
              </div>
            )}
          </div>

          <pre className="preview preview--text" style={{ marginTop: 12, maxHeight: 170 }}>
            {liveCss}
          </pre>
        </div>
      </div>
    </section>
  );
}

(CssShadowSurface as FeatureSurface).managesOptions = true;
export default CssShadowSurface;
