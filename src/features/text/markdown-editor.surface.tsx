import { useMemo, useRef, useState, type ChangeEvent, type DragEvent } from "react";
import DOMPurify from "dompurify";
import { marked } from "marked";
import {
  Check, ClipboardPaste, Code2, Copy, Download, Eye, FileUp, Play, RotateCcw, Sparkles, Square,
} from "lucide-react";
import { registerSurface, type FeatureSurface, type FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

const SAMPLE_MD = `# ToolKit Studio Notes

Write **Markdown** on the left and inspect the *DOMPurify-sanitized* preview on the right.

## Why local-first?

- Zero uploads — everything runs in this browser tab
- Instant preview with [CommonMark](https://commonmark.org) & GitHub-flavored tables
- Safe HTML output via \`DOMPurify.sanitize()\`

> Tip: Use the toolbar above to insert headings, code blocks, links, or tables.

\`\`\`ts
export function greet(name: string): string {
  return \`Hello, \${name}!\`;
}
\`\`\`

| Tool | Runs in | Network |
| :--- | :--- | :--- |
| Markdown Editor | Browser tab | None |
| HTML Sanitizer | DOMPurify | None |
`;

const SAMPLE_HTML = `<h1>Hello from HTML</h1>\n<p>Convert <strong>sanitized HTML</strong> back into <em>clean Markdown</em>.</p>\n<ul><li>Fast</li><li>Private</li></ul>`;

type ViewPane = "split" | "editor" | "preview" | "source";

function MarkdownEditorSurface(props: FeatureSurfaceProps) {
  const translate = props.t;
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (props.input.options ?? {}) as Record<string, unknown>;
  const mode = String(opts.mode ?? props.spec.preset?.mode ?? props.spec.id ?? "markdown-editor");
  const isHtmlToMd = mode === "html-to-markdown";
  const isToc = mode === "markdown-toc";
  const isFormatter = mode === "markdown-formatter";
  const sanitize = opts.sanitize !== false;

  const [pane, setPane] = useState<ViewPane>(
    mode === "markdown-preview" ? "preview" : mode === "markdown-to-html" ? "source" : "split",
  );
  const [copiedKey, setCopiedKey] = useState<string | null>(null);
  const [dragOver, setDragOver] = useState(false);

  const text = props.input.text ?? "";
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  const markCopied = (key: string) => {
    setCopiedKey(key);
    window.setTimeout(() => setCopiedKey((c) => (c === key ? null : c)), 1500);
  };

  const renderedHtml = useMemo(() => {
    if (!text.trim() || isHtmlToMd) return "";
    const parsed = marked.parse(text);
    const rawHtml = typeof parsed === "string" ? parsed : "";
    return sanitize ? DOMPurify.sanitize(rawHtml) : DOMPurify.sanitize(rawHtml);
  }, [text, isHtmlToMd, sanitize]);

  const tocText = useMemo(() => {
    if (!isToc || !text.trim()) return "";
    const used = new Map<string, number>();
    const entries: string[] = [];
    let inFence = false;
    for (const line of text.split(/\r?\n/)) {
      if (/^\s*(```|~~~)/.test(line)) { inFence = !inFence; continue; }
      if (inFence) continue;
      const m = line.match(/^(#{1,6})\s+(.+?)\s*#*\s*$/);
      if (m) {
        const base = m[2].toLowerCase().trim().replace(/[^\p{L}\p{N} -]/gu, "").replace(/ /g, "-").replace(/-+/g, "-");
        const count = used.get(base) ?? 0;
        used.set(base, count + 1);
        const anchor = count ? `${base}-${count}` : base;
        entries.push(`${"  ".repeat(m[1].length - 1)}- [${m[2]}](#${anchor})`);
      }
    }
    return entries.join("\n") || "No headings found.";
  }, [isToc, text]);

  const stats = useMemo(() => {
    const words = (text.match(/\p{L}[\p{L}\p{N}'’-]*/gu) ?? []).length;
    const lines = text ? text.split(/\r?\n/).length : 0;
    const readMin = Math.max(words ? 1 : 0, Math.ceil(words / 200));
    return { words, chars: text.length, lines, readMin };
  }, [text]);

  const insertSnippet = (before: string, after = "", placeholder = "text") => {
    const el = textareaRef.current;
    if (!el) {
      props.setInput({ text: `${text}${text ? "\n" : ""}${before}${placeholder}${after}` });
      return;
    }
    const start = el.selectionStart ?? text.length;
    const end = el.selectionEnd ?? text.length;
    const selected = text.slice(start, end) || placeholder;
    const next = text.slice(0, start) + before + selected + after + text.slice(end);
    props.setInput({ text: next });
    window.requestAnimationFrame(() => {
      el.focus();
      const cursorStart = start + before.length;
      el.setSelectionRange(cursorStart, cursorStart + selected.length);
    });
  };

  const handleFile = async (file: File | undefined) => {
    if (!file) return;
    props.setInput({ text: await file.text() });
  };

  const onDrop = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    setDragOver(false);
    void handleFile(e.dataTransfer.files?.[0]);
  };

  const handlePaste = async () => {
    try {
      const clip = await navigator.clipboard.readText();
      if (clip) props.setInput({ text: clip });
    } catch {
      window.dispatchEvent(new Event("lk:paste"));
    }
  };

  const downloadFile = (kind: "html" | "md") => {
    const content = kind === "html" ? (renderedHtml || props.result?.html || "") : (props.result?.text && (isHtmlToMd || isFormatter || isToc) ? props.result.text : text);
    if (!content) {
      props.download();
      return;
    }
    const isDocument = /^\s*<(!doctype|html)/i.test(content);
    const doc = kind === "html" && !isDocument ? `<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n<title>${props.spec.name}</title>\n</head>\n<body>\n${content}\n</body>\n</html>\n` : content;
    const blob = new Blob([doc], { type: kind === "html" ? "text/html;charset=utf-8" : "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${props.spec.id}.${kind === "html" ? "html" : props.spec.exports?.includes("txt") ? "txt" : "md"}`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  const primaryOutput = isToc
    ? (props.result?.text ?? tocText)
    : (isHtmlToMd || isFormatter)
      ? (props.result?.text ?? "")
      : renderedHtml;

  return (
    <section className="feature-surface dsh-feature-surface dsh-feature-markdown" aria-label={t("tool.markdown.studioLabel")}>
      <input
        ref={fileRef}
        type="file"
        accept=".md,.markdown,.txt,.html"
        className="sr-only"
        onChange={(e: ChangeEvent<HTMLInputElement>) => { void handleFile(e.target.files?.[0]); e.target.value = ""; }}
        aria-label={t("tool.markdown.openFileAria")}
      />

      <div className="dsh-feature-toolbar">
        <button type="button" className="btn btn--primary btn--sm" onClick={props.run} disabled={props.status === "running"}>
          <Play size={14} /> {t("action.run")}
        </button>
        {props.status === "running" && (
          <button type="button" className="btn btn--quiet btn--sm" onClick={props.cancel}>
            <Square size={13} /> {t("action.cancel")}
          </button>
        )}
        <button type="button" className="btn btn--quiet btn--sm" onClick={() => props.setInput({ text: isHtmlToMd ? SAMPLE_HTML : SAMPLE_MD })}>
          <Sparkles size={14} /> {t("image.compress.sample")}
        </button>
        <button type="button" className="btn btn--quiet btn--sm" onClick={() => fileRef.current?.click()}>
          <FileUp size={14} /> {t("tool.markdown.openFile")}
        </button>
        <button type="button" className="btn btn--quiet btn--sm" onClick={() => void handlePaste()}>
          <ClipboardPaste size={14} /> {t("action.paste")}
        </button>
        {text && (
          <button type="button" className="btn btn--quiet btn--sm" onClick={() => props.setInput({ text: "" })}>
            <RotateCcw size={14} /> {t("action.clear")}
          </button>
        )}
        <div style={{ marginLeft: "auto", display: "flex", gap: 6, flexWrap: "wrap" }}>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!primaryOutput}
            onClick={() => { props.copy(primaryOutput); markCopied("html"); }}
          >
            {copiedKey === "html" ? <Check size={14} /> : <Copy size={14} />}
            {copiedKey === "html" ? t("tool.copied") : isHtmlToMd || isToc || isFormatter ? t("tool.markdown.copyOutput") : t("tool.markdown.copyHtml")}
          </button>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!text && !props.result}
            onClick={() => downloadFile(isHtmlToMd || isToc || isFormatter ? "md" : "html")}
          >
            <Download size={14} /> {isHtmlToMd || isToc || isFormatter ? t("action.download") : t("tool.markdown.downloadHtml")}
          </button>
          {props.spec.id === "markdown-editor" && (
            <button type="button" className="btn btn--quiet btn--sm" disabled={!text} onClick={() => downloadFile("md")}>
              <Download size={14} /> {t("tool.markdown.downloadMd")}
            </button>
          )}
        </div>
      </div>

      {/* View tabs & formatting shortcuts */}
      <div style={{ display: "flex", flexWrap: "wrap", gap: 8, alignItems: "center", justifyContent: "space-between" }}>
        {!isHtmlToMd && !isToc && !isFormatter && (
          <div className="pane__tabs" role="tablist" aria-label={t("tool.markdown.viewAria")} style={{ marginBottom: 0, maxWidth: 380 }}>
            <button type="button" role="tab" aria-selected={pane === "split"} className={pane === "split" ? "is-active" : ""} onClick={() => setPane("split")}>{t("tool.markdown.split")}</button>
            <button type="button" role="tab" aria-selected={pane === "editor"} className={pane === "editor" ? "is-active" : ""} onClick={() => setPane("editor")}>{t("tool.markdown.editor")}</button>
            <button type="button" role="tab" aria-selected={pane === "preview"} className={pane === "preview" ? "is-active" : ""} onClick={() => setPane("preview")}><Eye size={12} style={{ display: "inline", marginRight: 4 }} />{t("tool.preview")}</button>
            <button type="button" role="tab" aria-selected={pane === "source"} className={pane === "source" ? "is-active" : ""} onClick={() => setPane("source")}><Code2 size={12} style={{ display: "inline", marginRight: 4 }} />HTML</button>
          </div>
        )}

        {!isHtmlToMd && (
          <div style={{ display: "flex", flexWrap: "wrap", gap: 4 }}>
            {[
              ["tool.markdown.h1", "# ", "", "Heading"],
              ["tool.markdown.h2", "## ", "", "Section"],
              ["tool.markdown.bold", "**", "**", "bold"],
              ["tool.markdown.italic", "*", "*", "italic"],
              ["tool.markdown.code", "`", "`", "code"],
              ["tool.markdown.link", "[", "](https://example.com)", "label"],
              ["tool.markdown.list", "- ", "", "item"],
              ["tool.markdown.quote", "> ", "", "quote"],
              ["tool.markdown.table", "\n| Col A | Col B |\n| :--- | :--- |\n| 1 | 2 |\n", "", ""],
            ].map(([label, before, after, placeholder]) => (
              <button
                key={label}
                type="button"
                className="chip"
                style={{ minHeight: 28, padding: "0 9px", fontSize: 11 }}
                onClick={() => insertSnippet(before, after, placeholder)}
              >
                {t(label)}
              </button>
            ))}
          </div>
        )}

        <span className="micro tnum" style={{ marginLeft: "auto" }}>
          {t("tool.markdown.stats", { words: stats.words, chars: stats.chars, lines: stats.lines, readMin: stats.readMin })}
        </span>
      </div>

      {props.error && (
        <div className="output-error card" role="alert">
          <strong>{t("tool.markdown.runnerError")}</strong>
          <p className="muted">{props.error}</p>
        </div>
      )}

      {/* Main Editor + Preview Split */}
      <div
        className={pane === "split" ? "generic-surface" : ""}
        style={pane !== "split" ? { display: "grid", gridTemplateColumns: "1fr" } : undefined}
      >
        {(pane === "split" || pane === "editor" || isHtmlToMd || isToc || isFormatter) && (
          <div
            className="pane"
            style={{ minHeight: 420, borderColor: dragOver ? "var(--local)" : undefined }}
            onDragOver={(e) => { e.preventDefault(); setDragOver(true); }}
            onDragLeave={() => setDragOver(false)}
            onDrop={onDrop}
          >
            <div className="pane__head" style={{ marginBottom: 10 }}>
              <div><span className="micro">{t("tool.markdown.source")}</span><strong>{isHtmlToMd ? t("tool.markdown.htmlInput") : "Markdown"}</strong></div>
              <button
                type="button"
                className="btn btn--quiet btn--sm"
                disabled={!text}
                onClick={() => { props.copy(text); markCopied("md"); }}
              >
                {copiedKey === "md" ? <Check size={13} /> : <Copy size={13} />}
                {copiedKey === "md" ? t("tool.copied") : t("tool.markdown.copySource")}
              </button>
            </div>
            <textarea
              ref={textareaRef}
              className="field tool-textarea"
              aria-label="Markdown"
              value={text}
              onChange={(e) => props.setInput({ text: e.target.value })}
              placeholder={isHtmlToMd ? t("tool.markdown.placeholderHtml") : t("tool.markdown.placeholderMd")}
              spellCheck={false}
              rows={16}
            />
          </div>
        )}

        {(pane !== "editor" || isHtmlToMd || isToc || isFormatter) && (
          <div className="pane pane--output" style={{ minHeight: 420 }}>
            <div className="pane__head" style={{ marginBottom: 10 }}>
              <div>
                <span className="micro">{t("tool.output")}</span>
                <strong>
                  {isToc ? t("tool.markdown.tocTitle") : isHtmlToMd ? t("tool.markdown.markdownOutput") : isFormatter ? t("tool.markdown.formattedMarkdown") : pane === "source" ? t("tool.markdown.sanitizedHtml") : t("tool.markdown.sanitizedPreview")}
                </strong>
              </div>
              <span className="chip" style={{ minHeight: 24, fontSize: 10, color: "var(--local-ink)", background: "var(--local-soft)" }}>
                {t("tool.markdown.sanitizedBadge")}
              </span>
            </div>

            {!text.trim() && !props.result ? (
              <div className="pane__placeholder">
                <strong className="muted">{t("tool.markdown.livePreview")}</strong>
                <p className="muted">{t("tool.markdown.startTyping")}</p>
                <button type="button" className="btn btn--quiet btn--sm" onClick={() => props.setInput({ text: isHtmlToMd ? SAMPLE_HTML : SAMPLE_MD })}>
                  <Sparkles size={14} /> {t("tool.markdown.loadSample")}
                </button>
              </div>
            ) : (pane === "source" || isHtmlToMd || isToc || isFormatter) ? (
              <pre className="dsh-feature-text" style={{ flex: 1 }}>
                {primaryOutput || "Click Run to transform input."}
              </pre>
            ) : (
              <div
                className="dsh-feature-html prose"
                style={{
                  flex: 1,
                  background: "var(--card)",
                  fontFamily: "var(--font-sans)",
                  fontSize: 15,
                  lineHeight: 1.7,
                  whiteSpace: "normal",
                  maxHeight: 520,
                }}
                dangerouslySetInnerHTML={{ __html: DOMPurify.sanitize(renderedHtml) }}
              />
            )}
          </div>
        )}
      </div>
    </section>
  );
}

(MarkdownEditorSurface as FeatureSurface).managesOptions = true;
registerSurface("markdown-editor", MarkdownEditorSurface, { managesOptions: true });
export default MarkdownEditorSurface;
