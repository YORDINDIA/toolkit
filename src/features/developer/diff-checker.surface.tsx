import { useMemo, useState } from "react";
import { ArrowLeftRight, Check, Copy, Download, Play, RotateCcw, Sparkles, Square } from "lucide-react";
import { registerSurface, type FeatureSurface, type FeatureSurfaceProps } from "../../core/ui-contract";
import { diffLines, diffToText, visitLineDiff, type DiffRow } from "../text/helpers/shared";
import { t as coreT } from "../../core/i18n";

const SAMPLE_LEFT = `function greet(name) {
  const label = "Hello, " + name;
  console.log(label);
  return label;
}

export default greet;`;

const SAMPLE_RIGHT = `function greet(name, punctuation = "!") {
  const label = \`Hello, \${name}\${punctuation}\`;
  return label.trim();
}

export { greet };
export default greet;`;

interface NumberedRow {
  type: DiffRow["type"];
  text: string;
  leftLine: number | null;
  rightLine: number | null;
}

function computeDiff(
  leftText: string,
  rightText: string,
  ignoreWhitespace: boolean,
  ignoreCase: boolean,
): { rows: NumberedRow[]; added: number; removed: number; equal: number; tooLarge: boolean } {
  const rawLeft = leftText.split(/\r?\n/);
  const rawRight = rightText.split(/\r?\n/);
  if (rawLeft.length * rawRight.length > 1_200_000) {
    return { rows: [], added: 0, removed: 0, equal: 0, tooLarge: true };
  }
  const normalize = (line: string) => {
    let v = ignoreWhitespace ? line.replace(/\s+/g, " ").trim() : line;
    if (ignoreCase) v = v.toLowerCase();
    return v;
  };
  const normalizeLines = ignoreWhitespace || ignoreCase;
  const a = normalizeLines ? rawLeft.map(normalize) : rawLeft;
  const b = normalizeLines ? rawRight.map(normalize) : rawRight;
  const rows: NumberedRow[] = [];
  let added = 0;
  let removed = 0;
  let equal = 0;
  visitLineDiff(a, b, (i, j) => {
    if (i < 0) {
      rows.push({ type: "add", text: rawRight[j], leftLine: null, rightLine: j + 1 });
      added++;
    } else if (j < 0) {
      rows.push({ type: "remove", text: rawLeft[i], leftLine: i + 1, rightLine: null });
      removed++;
    } else {
      rows.push({ type: "equal", text: rawRight[j], leftLine: i + 1, rightLine: j + 1 });
      equal++;
    }
  });
  return { rows, added, removed, equal, tooLarge: false };
}

export function DiffStudioSurface(props: FeatureSurfaceProps) {
  const { t: translate } = props;
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (props.input.options ?? {}) as Record<string, unknown>;
  const left = props.input.text ?? "";
  const right = typeof opts.second === "string" ? opts.second : "";
  const ignoreWhitespace = Boolean(opts.ignoreWhitespace);
  const ignoreCase = Boolean(opts.ignoreCase);
  const [layout, setLayout] = useState<"unified" | "split">("unified");
  const [copied, setCopied] = useState(false);

  const setOpt = (patch: Record<string, unknown>) => {
    props.setInput({ options: { ...opts, ...patch } });
  };

  const diff = useMemo(() => {
    if (!left && !right) return null;
    return computeDiff(left, right, ignoreWhitespace, ignoreCase);
  }, [left, right, ignoreWhitespace, ignoreCase]);

  const plainDiffText = useMemo(() => {
    if (diff && !diff.tooLarge) {
      return diffToText(diff.rows.map((r) => ({ type: r.type, text: r.text })));
    }
    if (left && right) {
      try {
        return diffToText(diffLines(left, right));
      } catch {
        return props.result?.text ?? "";
      }
    }
    return props.result?.text ?? "";
  }, [diff, left, right, props.result]);

  const loadSample = () => {
    props.setInput({ text: SAMPLE_LEFT, options: { ...opts, second: SAMPLE_RIGHT } });
  };

  const swapSides = () => {
    props.setInput({ text: right, options: { ...opts, second: left } });
  };

  const clearAll = () => {
    props.setInput({ text: "", options: { ...opts, second: "" } });
  };

  const downloadDiff = () => {
    if (!plainDiffText) {
      props.download();
      return;
    }
    const blob = new Blob([plainDiffText], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${props.spec.id}.txt`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  return (
    <section className="feature-surface dsh-feature-surface dsh-feature-diff" aria-label="Diff Checker">
      <div className="dsh-feature-toolbar">
        <button type="button" className="btn btn--primary btn--sm" onClick={props.run} disabled={props.status === "running"}>
          <Play size={14} /> {t("action.run")}
        </button>
        {props.status === "running" && (
          <button type="button" className="btn btn--quiet btn--sm" onClick={props.cancel}>
            <Square size={13} /> {t("action.cancel")}
          </button>
        )}
        <button type="button" className="btn btn--quiet btn--sm" onClick={loadSample}>
          <Sparkles size={14} /> {t("image.compress.sample")}
        </button>
        <button type="button" className="btn btn--quiet btn--sm" onClick={swapSides}>
          <ArrowLeftRight size={14} /> {t("tool.diff.swap")}
        </button>
        {(left || right) && (
          <button type="button" className="btn btn--quiet btn--sm" onClick={clearAll}>
            <RotateCcw size={14} /> {t("action.clear")}
          </button>
        )}
        <div style={{ marginLeft: "auto", display: "flex", gap: 6 }}>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!plainDiffText}
            onClick={() => { props.copy(plainDiffText); setCopied(true); window.setTimeout(() => setCopied(false), 1500); }}
          >
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? t("tool.copied") : t("action.copy")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" disabled={!plainDiffText && !props.result} onClick={downloadDiff}>
            <Download size={14} /> {t("action.download")}
          </button>
        </div>
      </div>

      {/* Options & summary badges */}
      <div style={{ display: "flex", flexWrap: "wrap", gap: 8, alignItems: "center" }}>
        <button
          type="button"
          className={`chip${ignoreWhitespace ? " is-active" : ""}`}
          aria-pressed={ignoreWhitespace}
          onClick={() => setOpt({ ignoreWhitespace: !ignoreWhitespace })}
        >
          {t("tool.diff.ignoreWhitespace")}
        </button>
        <button
          type="button"
          className={`chip${ignoreCase ? " is-active" : ""}`}
          aria-pressed={ignoreCase}
          onClick={() => setOpt({ ignoreCase: !ignoreCase })}
        >
          {t("tool.diff.ignoreCase")}
        </button>

        <div className="pane__tabs" role="tablist" aria-label={t("tool.diff.layout")} style={{ marginBottom: 0, width: 210 }}>
          <button type="button" role="tab" aria-selected={layout === "unified"} className={layout === "unified" ? "is-active" : ""} onClick={() => setLayout("unified")}>{t("tool.diff.unified")}</button>
          <button type="button" role="tab" aria-selected={layout === "split"} className={layout === "split" ? "is-active" : ""} onClick={() => setLayout("split")}>{t("tool.diff.sideBySide")}</button>
        </div>

        {diff && !diff.tooLarge && (
          <div style={{ marginLeft: "auto", display: "flex", gap: 6, flexWrap: "wrap" }}>
            <span className="chip tnum" style={{ minHeight: 28, fontSize: 12, color: "var(--success-ink)", background: "var(--success-soft)" }}>
              {t("tool.diff.added", { count: diff.added })}
            </span>
            <span className="chip tnum" style={{ minHeight: 28, fontSize: 12, color: "var(--danger-ink)", background: "var(--danger-soft)" }}>
              {t("tool.diff.removed", { count: diff.removed })}
            </span>
            <span className="chip tnum" style={{ minHeight: 28, fontSize: 12 }}>
              {t("tool.diff.unchanged", { count: diff.equal })}
            </span>
          </div>
        )}
      </div>

      {/* Side-by-side input textareas */}
      <div className="generic-surface">
        <div className="pane" style={{ minHeight: 240 }}>
          <div className="pane__head" style={{ marginBottom: 10 }}>
            <div><span className="micro">{t("tool.diff.left")}</span><strong>{t("tool.diff.original")}</strong></div>
            <span className="micro tnum">{t("tool.diff.lines", { count: left ? left.split(/\r?\n/).length : 0 })}</span>
          </div>
          <textarea
            className="field tool-textarea"
            aria-label={t("tool.diff.originalText")}
            value={left}
            onChange={(e) => props.setInput({ text: e.target.value })}
            placeholder={t("tool.diff.originalPlaceholder")}
            spellCheck={false}
            rows={10}
            style={{ minHeight: 180 }}
          />
        </div>

        <div className="pane" style={{ minHeight: 240 }}>
          <div className="pane__head" style={{ marginBottom: 10 }}>
            <div><span className="micro">{t("tool.diff.right")}</span><strong>{t("tool.diff.modified")}</strong></div>
            <span className="micro tnum">{t("tool.diff.lines", { count: right ? right.split(/\r?\n/).length : 0 })}</span>
          </div>
          <textarea
            className="field tool-textarea"
            aria-label={t("tool.diff.modifiedText")}
            value={right}
            onChange={(e) => setOpt({ second: e.target.value })}
            placeholder={t("tool.diff.modifiedPlaceholder")}
            spellCheck={false}
            rows={10}
            style={{ minHeight: 180 }}
          />
        </div>
      </div>

      {props.error && (
        <div className="output-error card" role="alert">
          <strong>{t("tool.diff.couldNotCompare")}</strong>
          <p className="muted">{props.error}</p>
        </div>
      )}

      {/* Color-coded diff output */}
      <div className="card" style={{ overflow: "hidden" }}>
        <div className="pane__head" style={{ padding: "12px 16px", marginBottom: 0, borderBottom: "1px solid var(--rule)", background: "var(--card-2)" }}>
          <div><span className="micro">{t("tool.diff.resultHeading")}</span><strong>{diff ? (diff.added === 0 && diff.removed === 0 ? t("tool.diff.noDifferences") : t("tool.diff.changedLines", { count: diff.added + diff.removed })) : t("tool.diff.waitingForInput")}</strong></div>
        </div>
        {!diff ? (
          <div className="pane__placeholder" style={{ minHeight: 140 }}>
            <p className="muted">{t("tool.diff.enterBoth")}</p>
          </div>
        ) : diff.tooLarge ? (
          <div className="pane__placeholder" style={{ minHeight: 140 }}>
            <p className="muted">{t("tool.diff.tooLarge")}</p>
          </div>
        ) : layout === "unified" ? (
          <div className="preview preview--diff" style={{ border: 0, marginTop: 0, maxHeight: 460, padding: 0 }}>
            {diff.rows.map((row, idx) => (
              <div
                key={idx}
                className={row.type === "add" ? "is-add" : row.type === "remove" ? "is-remove" : ""}
                style={{ display: "grid", gridTemplateColumns: "44px 44px 22px 1fr", gap: 6, padding: "2px 12px", borderBottom: "1px solid var(--rule)", whiteSpace: "pre-wrap" }}
              >
                <span className="faint tnum" style={{ textAlign: "right" }}>{row.leftLine ?? ""}</span>
                <span className="faint tnum" style={{ textAlign: "right" }}>{row.rightLine ?? ""}</span>
                <span style={{ fontWeight: 700, textAlign: "center" }}>{row.type === "add" ? "+" : row.type === "remove" ? "-" : " "}</span>
                <span>{row.text || " "}</span>
              </div>
            ))}
          </div>
        ) : (
          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", maxHeight: 460, overflow: "auto", fontFamily: "var(--font-mono)", fontSize: 12, lineHeight: 1.65 }}>
            {diff.rows.map((row, idx) => (
              <div key={idx} style={{ display: "contents" }}>
                <div
                  className={row.type === "remove" ? "is-remove" : ""}
                  style={{
                    display: "grid",
                    gridTemplateColumns: "36px 1fr",
                    padding: "2px 10px",
                    borderBottom: "1px solid var(--rule)",
                    borderRight: "1px solid var(--rule)",
                    background: row.type === "remove" ? "var(--danger-soft)" : row.type === "add" ? "var(--inset)" : "transparent",
                    color: row.type === "remove" ? "var(--danger)" : "var(--ink)",
                    whiteSpace: "pre-wrap",
                    wordBreak: "break-word",
                  }}
                >
                  <span className="faint tnum">{row.leftLine ?? ""}</span>
                  <span>{row.type === "add" ? "" : row.text || " "}</span>
                </div>
                <div
                  className={row.type === "add" ? "is-add" : ""}
                  style={{
                    display: "grid",
                    gridTemplateColumns: "36px 1fr",
                    padding: "2px 10px",
                    borderBottom: "1px solid var(--rule)",
                    background: row.type === "add" ? "var(--success-soft)" : row.type === "remove" ? "var(--inset)" : "transparent",
                    color: row.type === "add" ? "var(--success-ink)" : "var(--ink)",
                    whiteSpace: "pre-wrap",
                    wordBreak: "break-word",
                  }}
                >
                  <span className="faint tnum">{row.rightLine ?? ""}</span>
                  <span>{row.type === "remove" ? "" : row.text || " "}</span>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </section>
  );
}

(DiffStudioSurface as FeatureSurface).managesOptions = true;
registerSurface("diff-checker", DiffStudioSurface, { managesOptions: true });
export default DiffStudioSurface;
