import { useEffect, useMemo, useRef, useState } from "react";
import DOMPurify from "dompurify";
import { Check, Code2, Copy, Download, Play, RotateCcw, Sparkles, Square, Terminal, Trash2 } from "lucide-react";
import { registerSurface, type FeatureSurface, type FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

type PlaygroundLang = "html" | "css" | "javascript";

const SAMPLE_HTML = `<style>
  body { font-family: system-ui, sans-serif; padding: 24px; background: #fcfbf8; color: #1d1c1a; }
  .card { max-width: 420px; padding: 20px; border: 1px solid rgba(29,28,26,.12); border-radius: 16px; background: #fff; }
  .badge { display: inline-block; padding: 4px 10px; border-radius: 999px; background: rgba(46,143,150,.12); color: #175861; font-size: 12px; font-weight: 700; }
  h1 { margin: 12px 0 8px; font-size: 22px; }
  p { margin: 0; color: #5e5b55; line-height: 1.5; }
</style>
<div class="card">
  <span class="badge">Local Sandbox</span>
  <h1>Hello from ToolKit</h1>
  <p>Edit this HTML and CSS on the left to preview safely inside a locked-down iframe.</p>
</div>`;

const SAMPLE_CSS = `.card {
  max-width: 380px;
  padding: 22px;
  border-radius: 18px;
  background: linear-gradient(135deg, #fff1eb, #fcfbf8);
  border: 1px solid rgba(255, 90, 31, 0.25);
  box-shadow: 0 12px 24px rgba(60, 48, 30, 0.08);
  font-family: system-ui, sans-serif;
}
.card h1 {
  margin: 0 0 8px;
  color: #1d1c1a;
  font-size: 22px;
}
.card p {
  margin: 0 0 14px;
  color: #5e5b55;
}
.pill {
  display: inline-block;
  padding: 6px 14px;
  border-radius: 999px;
  background: #ff5a1f;
  color: #1d1c1a;
  font-weight: 700;
  font-size: 13px;
}`;

const DEFAULT_CSS_MARKUP = `<div class="card">\n  <h1>Styled locally</h1>\n  <p>Tweak the CSS rules on the left or edit this HTML snippet.</p>\n  <span class="pill">CSS Sandbox</span>\n</div>`;

const SAMPLE_JS = `const tools = ["JSON Studio", "CSV Studio", "Regex Tester"];
console.log("Loaded", tools.length, "tools");

const summary = tools.map((name, i) => ({ index: i + 1, name }));
console.log("Tools:", summary);

console.warn("Network access is blocked by CSP in this sandbox.");`;

interface ConsoleEntry {
  id: number;
  level: "log" | "info" | "warn" | "error";
  text: string;
}

// Writes the console text held in React state. Used by the javascript console only.
function downloadConsoleText(entries: ConsoleEntry[]): void {
  const blob = new Blob([entries.map((entry) => entry.text).join("\n") + "\n"], { type: "text/plain" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = "javascript-playground.txt";
  link.click();
  URL.revokeObjectURL(url);
}

function buildJsSandboxDoc(code: string, runId: number): string {
  // Android supplies a per-page nonce for this sandboxed srcdoc, which
  // inherits the stricter script policy of the enclosing local document.
  const nonce = document.querySelector<HTMLMetaElement>('meta[name="toolkit-sandbox-nonce"]')?.content;
  const attribute = nonce && /^[a-zA-Z0-9+-]+$/.test(nonce) ? ` nonce="${nonce}"` : "";
  const escaped = code.replace(/<\/script/gi, "<\\/script");
  return `<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline';" />
<style>
  body { margin: 0; padding: 14px; font: 13px/1.6 ui-monospace, monospace; color: #1d1c1a; background: #fcfbf8; }
  .line { padding: 3px 0; border-bottom: 1px solid rgba(29,28,26,.08); white-space: pre-wrap; word-break: break-word; }
  .warn { color: #a5360b; }
  .error { color: #a32e1e; font-weight: 600; }
</style>
</head>
<body>
<div id="out"></div>
<script${attribute}>
(function() {
  const runId = ${runId};
  const out = document.getElementById("out");
  const fmt = (v) => {
    if (typeof v === "string") return v;
    if (v instanceof Error) return v.stack || v.message;
    try { return JSON.stringify(v, null, 2); } catch { return String(v); }
  };
  const emit = (level, args) => {
    const text = args.map(fmt).join(" ");
    const div = document.createElement("div");
    div.className = "line " + level;
    div.textContent = "[" + level + "] " + text;
    out.appendChild(div);
    try {
      window.parent.postMessage({ source: "lk-js-sandbox", runId, level, text }, "*");
    } catch {}
  };
  console.log = (...a) => emit("log", a);
  console.info = (...a) => emit("info", a);
  console.warn = (...a) => emit("warn", a);
  console.error = (...a) => emit("error", a);
  const t0 = performance.now();
  try {
    ${escaped}
    const ms = Math.round((performance.now() - t0) * 100) / 100;
    window.parent.postMessage({ source: "lk-js-sandbox-done", runId, ms }, "*");
  } catch (err) {
    emit("error", [err && err.message ? err.message : String(err)]);
    window.parent.postMessage({ source: "lk-js-sandbox-done", runId, ms: Math.round((performance.now() - t0) * 100) / 100 }, "*");
  }
})();
</script>
</body>
</html>`;
}

export function PlaygroundStudioSurface(props: FeatureSurfaceProps) {
  const { t: translate } = props;
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (props.input.options ?? {}) as Record<string, unknown>;
  const lang = (String(opts.language ?? props.spec.preset?.language ?? "html") as PlaygroundLang) || "html";
  const markup = typeof opts.markup === "string" ? opts.markup : DEFAULT_CSS_MARKUP;
  const code = props.input.text ?? "";

  const [autoRun, setAutoRun] = useState(true);
  const [runVersion, setRunVersion] = useState(1);
  const [execMs, setExecMs] = useState<number | null>(null);
  const [logs, setLogs] = useState<ConsoleEntry[]>([]);
  const [copied, setCopied] = useState(false);
  const preloadedRef = useRef(false);
  const logSeq = useRef(1);

  const setOpt = (patch: Record<string, unknown>) => props.setInput({ options: { ...opts, ...patch } });

  useEffect(() => {
    if (preloadedRef.current) return;
    preloadedRef.current = true;
    if (!code) {
      props.setInput({
        text: lang === "css" ? SAMPLE_CSS : lang === "javascript" ? SAMPLE_JS : SAMPLE_HTML,
        options: lang === "css" && !opts.markup ? { ...opts, markup: DEFAULT_CSS_MARKUP } : opts,
      });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (lang !== "javascript") return;
    const onMessage = (event: MessageEvent) => {
      const data = event.data as { source?: string; runId?: number; level?: ConsoleEntry["level"]; text?: string; ms?: number } | null;
      if (!data || data.runId !== runVersion) return;
      if (data.source === "lk-js-sandbox" && data.text !== undefined) {
        setLogs((prev) => [...prev.slice(-199), { id: logSeq.current++, level: data.level ?? "log", text: data.text! }]);
      } else if (data.source === "lk-js-sandbox-done") {
        setExecMs(typeof data.ms === "number" ? data.ms : 0);
      }
    };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, [lang, runVersion]);

  useEffect(() => {
    if (lang !== "javascript" || !autoRun) return;
    const timer = window.setTimeout(() => {
      setLogs([]);
      setExecMs(null);
      setRunVersion((v) => v + 1);
    }, 250);
    return () => window.clearTimeout(timer);
  }, [code, lang, autoRun]);

  const sanitizedHtmlDoc = useMemo(() => {
    if (lang === "html") {
      return DOMPurify.sanitize(code, {
        ADD_TAGS: ["style"],
        FORBID_TAGS: ["script", "iframe", "object", "embed"],
        FORCE_BODY: true,
      });
    }
    if (lang === "css") {
      const safeCss = code.replace(/<\/style/gi, "");
      const combined = `<style>${safeCss}</style>${markup}`;
      return DOMPurify.sanitize(combined, {
        ADD_TAGS: ["style"],
        FORBID_TAGS: ["script", "iframe", "object", "embed"],
        FORCE_BODY: true,
      });
    }
    return "";
  }, [lang, code, markup]);

  const jsDoc = useMemo(() => {
    if (lang !== "javascript") return "";
    return buildJsSandboxDoc(code, runVersion);
  }, [lang, code, runVersion]);

  const triggerRun = () => {
    if (lang === "javascript") {
      setLogs([]);
      setExecMs(null);
      setRunVersion((v) => v + 1);
    }
    props.run();
  };

  const loadSample = () => {
    props.setInput({
      text: lang === "css" ? SAMPLE_CSS : lang === "javascript" ? SAMPLE_JS : SAMPLE_HTML,
      options: lang === "css" ? { ...opts, markup: DEFAULT_CSS_MARKUP } : opts,
    });
  };

  const downloadFile = () => {
    const ext = lang === "css" ? "css" : lang === "javascript" ? "js" : "html";
    const blob = new Blob([code], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${props.spec.id}.${ext}`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  // CSS mode only: the preview document (sanitizedHtmlDoc) wrapped as a complete HTML file.
  const downloadHtml = () => {
    const page = `<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8" />\n<meta name="viewport" content="width=device-width, initial-scale=1" />\n<title>${props.spec.name}</title>\n</head>\n<body>\n${sanitizedHtmlDoc}\n</body>\n</html>\n`;
    const url = URL.createObjectURL(new Blob([page], { type: "text/html;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `${props.spec.id}.html`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  return (
    <section className="feature-surface dsh-feature-surface dsh-feature-playground" aria-label={t("tool.playground.sectionLabel", { lang: lang.toUpperCase() })}>
      <div className="dsh-feature-toolbar">
        <button type="button" className="btn btn--primary btn--sm" onClick={triggerRun} disabled={props.status === "running"}>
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
        {lang === "javascript" && (
          <button
            type="button"
            className={`chip${autoRun ? " is-active" : ""}`}
            aria-pressed={autoRun}
            onClick={() => setAutoRun((a) => !a)}
          >
            {t("tool.playground.autoRun")}
          </button>
        )}
        {code && (
          <button type="button" className="btn btn--quiet btn--sm" onClick={() => { props.setInput({ text: "" }); setLogs([]); }}>
            <RotateCcw size={14} /> {t("action.clear")}
          </button>
        )}
        <div style={{ marginLeft: "auto", display: "flex", gap: 6 }}>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!code}
            onClick={() => { props.copy(code); setCopied(true); window.setTimeout(() => setCopied(false), 1500); }}
          >
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? t("tool.copied") : t("action.copy")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" disabled={!code} onClick={downloadFile}>
            <Download size={14} /> {t("action.download")}
          </button>
          {lang === "css" && (
            <button type="button" className="btn btn--quiet btn--sm" disabled={!code} onClick={downloadHtml}>
              <Download size={14} /> {t("tool.playground.downloadHtml")}
            </button>
          )}
        </div>
      </div>

      {props.error && (
        <div className="output-error card" role="alert">
          <strong>{t("tool.playground.error")}</strong>
          <p className="muted">{props.error}</p>
        </div>
      )}

      <div className="generic-surface">
        <div className="pane" style={{ minHeight: 420, gap: 12 }}>
          <div className="pane__head" style={{ marginBottom: 0 }}>
            <div><span className="micro">{t("tool.playground.editor")}</span><strong>{lang === "css" ? t("tool.playground.cssStylesheet") : lang === "javascript" ? "JavaScript" : "HTML + CSS"}</strong></div>
            <span className="micro tnum">{t("tool.diff.lines", { count: code.split(/\r?\n/).length })}</span>
          </div>
          <textarea
            className="field tool-textarea"
            aria-label={t("tool.playground.code")}
            value={code}
            onChange={(e) => props.setInput({ text: e.target.value })}
            placeholder={t("tool.playground.writeCode", { lang: lang.toUpperCase() })}
            spellCheck={false}
            rows={lang === "css" ? 10 : 16}
          />
          {lang === "css" && (
            <div style={{ display: "grid", gap: 6 }}>
              <label className="micro" htmlFor="css-target-markup">{t("tool.playground.targetMarkup")}</label>
              <textarea
                id="css-target-markup"
                className="field tool-textarea"
                aria-label={t("tool.playground.targetMarkupAria")}
                value={markup}
                onChange={(e) => setOpt({ markup: e.target.value })}
                spellCheck={false}
                rows={5}
                style={{ minHeight: 110 }}
              />
            </div>
          )}
        </div>

        <div className="pane pane--output" style={{ minHeight: 420, gap: 12 }}>
          <div className="pane__head" style={{ marginBottom: 0 }}>
            <div>
              <span className="micro">{t("tool.playground.lockedSandbox")}</span>
              <strong>{lang === "javascript" ? t("tool.playground.consoleExecution") : t("tool.playground.livePreview")}</strong>
            </div>
            <span className="chip" style={{ minHeight: 24, fontSize: 10, color: "var(--local-ink)", background: "var(--local-soft)" }}>
              {t("tool.playground.zeroNetwork")}
            </span>
          </div>

          {lang === "javascript" ? (
            <>
              <div className="card" style={{ flex: 1, minHeight: 260, maxHeight: 360, overflow: "auto", background: "var(--card)" }}>
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", padding: "8px 12px", borderBottom: "1px solid var(--rule)", background: "var(--card-2)" }}>
                  <span className="micro" style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
                    <Terminal size={12} /> {t("tool.playground.consoleCount", { count: logs.length })}
                    {execMs !== null && ` · ${execMs} ms`}
                  </span>
                  {logs.length > 0 && (
                    <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 26, fontSize: 11 }} onClick={() => downloadConsoleText(logs)}>
                      {t("tool.playground.downloadTxt")}
                    </button>
                  )}
                  <button type="button" className="btn btn--quiet btn--sm" style={{ minHeight: 26, fontSize: 11 }} onClick={() => setLogs([])}>
                    <Trash2 size={12} /> {t("tool.playground.clearConsole")}
                  </button>
                </div>
                {logs.length === 0 ? (
                  <p className="muted" style={{ padding: 14, fontSize: 13 }}>
                    {t("tool.playground.consoleHintBefore")}<code>console.log(...)</code>{t("tool.playground.consoleHintAfter")}
                  </p>
                ) : (
                  <ul style={{ fontFamily: "var(--font-mono)", fontSize: 12 }}>
                    {logs.map((entry) => (
                      <li
                        key={entry.id}
                        style={{
                          padding: "6px 12px",
                          borderBottom: "1px solid var(--rule)",
                          whiteSpace: "pre-wrap",
                          wordBreak: "break-word",
                          color: entry.level === "error" ? "var(--danger-ink)" : entry.level === "warn" ? "var(--accent-ink)" : "var(--ink)",
                          background: entry.level === "error" ? "var(--danger-soft)" : entry.level === "warn" ? "var(--accent-soft)" : "transparent",
                        }}
                      >
                        <span className="micro" style={{ marginRight: 8 }}>{entry.level}</span>
                        {entry.text}
                      </li>
                    ))}
                  </ul>
                )}
              </div>
              <iframe
                key={runVersion}
                className="sr-only"
                title={t("tool.playground.jsSandboxTitle")}
                sandbox="allow-scripts"
                srcDoc={jsDoc}
              />
            </>
          ) : (
            <iframe
              className="preview preview--frame"
              title={t("tool.playground.sandboxTitle", { lang: lang.toUpperCase() })}
              sandbox=""
              srcDoc={sanitizedHtmlDoc}
              style={{ flex: 1, minHeight: 340, height: "100%" }}
            />
          )}

          <p className="output-notice" style={{ marginBottom: 0 }}>
            <Code2 size={14} style={{ display: "inline", marginRight: 6, verticalAlign: "text-bottom" }} />
            {lang === "javascript"
              ? t("tool.playground.jsNotice")
              : t("tool.playground.htmlNotice")}
          </p>
        </div>
      </div>
    </section>
  );
}

(PlaygroundStudioSurface as FeatureSurface).managesOptions = true;
registerSurface("html-playground", PlaygroundStudioSurface, { managesOptions: true });
export default PlaygroundStudioSurface;
