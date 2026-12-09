import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import {
  AlertCircle, BookOpen, Check, ChevronDown, Copy, Download, Play, RotateCcw, Sparkles, Square,
} from "lucide-react";
import { registerSurface, type FeatureSurface, type FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

interface PatternPreset {
  id: string;
  name: string;
  pattern: string;
  flags: string;
  sample: string;
  description: string;
}

const PATTERN_LIBRARY: PatternPreset[] = [
  {
    id: "email",
    name: "tool.regex.preset.email",
    pattern: "([\\p{L}\\p{N}._%+-]+)@([\\p{L}\\p{N}.-]+\\.\\p{L}{2,})",
    flags: "gu",
    sample: "Contact ada@toolkit.love or support+urgent@example.co.uk for details.",
    description: "tool.regex.desc.email",
  },
  {
    id: "url",
    name: "tool.regex.preset.url",
    pattern: "https?:\\/\\/([^\\s<>\"'\\/]+)(\\/[^\\s<>\"']*)?",
    flags: "gi",
    sample: "Visit https://toolkit.love/tools/regex-tester or http://example.com:8080/docs?q=1",
    description: "tool.regex.desc.url",
  },
  {
    id: "phone",
    name: "tool.regex.preset.phone",
    pattern: "(?:\\+?(\\d{1,3})[\\s.-]?)?(?:\\((\\d{2,4})\\)|(\\d{2,4}))[\\s.-]?(\\d{3,4})[\\s.-]?(\\d{3,4})",
    flags: "g",
    sample: "Call +1 (415) 555-0192 or +44 20 7946 0958 or 555-014-8820.",
    description: "tool.regex.desc.phone",
  },
  {
    id: "iso-date",
    name: "tool.regex.preset.isoDate",
    pattern: "\\b(\\d{4})-(\\d{2})-(\\d{2})(?:T(\\d{2}:\\d{2}:\\d{2})(?:\\.\\d+)?Z?)?\\b",
    flags: "g",
    sample: "Created on 2026-04-12 and shipped 2026-12-03T18:30:00Z.",
    description: "tool.regex.desc.isoDate",
  },
  {
    id: "ipv4",
    name: "tool.regex.preset.ipv4",
    pattern: "\\b((?:25[0-5]|2[0-4]\\d|1?\\d?\\d)\\.){3}(?:25[0-5]|2[0-4]\\d|1?\\d?\\d)\\b",
    flags: "g",
    sample: "Gateway 192.168.1.1 -> DNS 8.8.8.8 (invalid: 999.10.0.1)",
    description: "tool.regex.desc.ipv4",
  },
  {
    id: "hex-color",
    name: "tool.regex.preset.hexColor",
    pattern: "#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\\b",
    flags: "g",
    sample: "Tokens: --accent: #ff5a1f; --local: #2e8f96; --ink: #1d1c1a; --short: #fff;",
    description: "tool.regex.desc.hexColor",
  },
  {
    id: "uuid",
    name: "tool.regex.preset.uuid",
    pattern: "\\b([0-9a-fA-F]{8})-([0-9a-fA-F]{4})-([1-8][0-9a-fA-F]{3})-([89abAB][0-9a-fA-F]{3})-([0-9a-fA-F]{12})\\b",
    flags: "g",
    sample: "id=550e8400-e29b-41d4-a716-446655440000, trace=123e4567-e89b-12d3-a456-426614174000",
    description: "tool.regex.desc.uuid",
  },
  {
    id: "slug",
    name: "tool.regex.preset.slug",
    pattern: "\\b[a-z0-9]+(?:-[a-z0-9]+)+\\b",
    flags: "g",
    sample: "Routes: /tools/json-studio/, /tools/regex-tester/, /tools/csv-to-json/",
    description: "tool.regex.desc.slug",
  },
  {
    id: "semver",
    name: "tool.regex.preset.semver",
    pattern: "\\bv?(\\d+)\\.(\\d+)\\.(\\d+)(?:-([\\w.-]+))?(?:\\+([\\w.-]+))?\\b",
    flags: "g",
    sample: "Upgrading v1.4.2 -> 2.0.0-rc.1+build.42 (ignore 1.2)",
    description: "tool.regex.desc.semver",
  },
  {
    id: "duplicate-words",
    name: "tool.regex.preset.duplicateWords",
    pattern: "\\b(\\w+)\\s+\\1\\b",
    flags: "gi",
    sample: "This sentence has the the repeated word and a a typo.",
    description: "tool.regex.desc.duplicateWords",
  },
  {
    id: "html-tag",
    name: "tool.regex.preset.htmlTag",
    pattern: "<([a-zA-Z][a-zA-Z0-9-]*)([^>]*)>([\\s\\S]*?)<\\/\\1>",
    flags: "g",
    sample: '<button class="btn">Run</button> and <span data-id="1">OK</span>',
    description: "tool.regex.desc.htmlTag",
  },
];

const CHEATSHEET: Array<[string, string]> = [
  ["\\d / \\D", "tool.regex.cs.digit"],
  ["\\w / \\W", "tool.regex.cs.word"],
  ["\\s / \\S", "tool.regex.cs.space"],
  [".", "tool.regex.cs.any"],
  ["^ / $", "tool.regex.cs.anchor"],
  ["\\b", "tool.regex.cs.boundary"],
  ["* + ?", "tool.regex.cs.quant"],
  ["{n,m}", "tool.regex.cs.range"],
  ["(...)", "tool.regex.cs.group"],
  ["(?:...)", "tool.regex.cs.nonCapture"],
  ["(?=...) / (?!...)", "tool.regex.cs.lookaround"],
  ["\\1", "tool.regex.cs.backref"],
];

const ALL_FLAGS: Array<{ flag: string; label: string }> = [
  { flag: "g", label: "pages.shortcutsGlobal" },
  { flag: "i", label: "tool.regex.flag.case" },
  { flag: "m", label: "tool.regex.flag.multiline" },
  { flag: "s", label: "tool.regex.flag.dotall" },
  { flag: "u", label: "tool.regex.flag.unicode" },
  { flag: "y", label: "tool.regex.flag.sticky" },
];

const DEFAULT_SAMPLE = {
  pattern: "([\\p{L}\\p{N}._%+-]+)@([\\p{L}\\p{N}.-]+\\.\\p{L}{2,})",
  flags: "gu",
  text: "Team contacts:\n- Ada Lovelace <ada@toolkit.love>\n- Grace Hopper <grace@compiler.org>\n- Release bot <ci+builds@example.io>",
};

const HIGHLIGHT_BG = [
  "var(--accent-soft)",
  "var(--local-soft)",
  "var(--success-soft)",
];
const HIGHLIGHT_BORDER = [
  "var(--primary)",
  "var(--local)",
  "var(--success)",
];

interface MatchRecord {
  index: number;
  end: number;
  match: string;
  groups: string[];
}

function RegexTesterSurface(props: FeatureSurfaceProps) {
  const { t: translate } = props;
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (props.input.options ?? {}) as Record<string, unknown>;
  const mode = String(opts.mode ?? props.spec.preset?.mode ?? props.spec.id ?? "regex-tester");
  const isLibrary = mode === "regex-library" || props.spec.id === "regex-library";
  const isEscape = mode === "regex-escape" || props.spec.id === "regex-escape";
  const isSplitter = mode === "regex-splitter" || props.spec.id === "regex-splitter";
  const isExtractor = mode === "regex-match-extractor" || props.spec.id === "regex-match-extractor";

  const pattern = typeof opts.pattern === "string" ? opts.pattern : "";
  const flags = typeof opts.flags === "string" ? opts.flags : "g";
  const replacement = typeof opts.replacement === "string" ? opts.replacement : "";
  const text = props.input.text ?? "";

  const [showReplace, setShowReplace] = useState(Boolean(replacement));
  const [libraryOpen, setLibraryOpen] = useState(isLibrary);
  const [cheatsheetOpen, setCheatsheetOpen] = useState(false);
  const [libFilter, setLibFilter] = useState("");
  const [copied, setCopied] = useState(false);
  const preloadedRef = useRef(false);

  const setOpt = (patch: Record<string, unknown>) => {
    props.setInput({ options: { ...opts, ...patch } });
  };

  // Preload helpful sample on initial empty mount (once per session/mount)
  useEffect(() => {
    if (preloadedRef.current) return;
    preloadedRef.current = true;
    if (!text && !pattern && !isEscape) {
      props.setInput({
        text: isSplitter ? "apple, banana; cherry | date" : DEFAULT_SAMPLE.text,
        options: {
          ...opts,
          pattern: isSplitter ? "[,;|]\\s*" : DEFAULT_SAMPLE.pattern,
          flags: isSplitter ? "g" : DEFAULT_SAMPLE.flags,
        },
      });
    } else if (!text && isEscape) {
      props.setInput({ text: "price ($9.99) + tax [10%]?" });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const toggleFlag = (f: string) => {
    const next = flags.includes(f) ? flags.replaceAll(f, "") : `${flags}${f}`;
    setOpt({ flags: next });
  };

  const applyPreset = (preset: PatternPreset) => {
    props.setInput({
      text: preset.sample,
      options: { ...opts, pattern: preset.pattern, flags: preset.flags },
    });
  };

  const loadSample = () => {
    if (isEscape) {
      props.setInput({ text: "https://example.com/search?q=a+b*(c)[0]" });
    } else if (isSplitter) {
      props.setInput({ text: "alpha, beta; gamma\ndelta | epsilon", options: { ...opts, pattern: "[,;|\\n]\\s*", flags: "g" } });
    } else {
      props.setInput({
        text: DEFAULT_SAMPLE.text,
        options: { ...opts, pattern: DEFAULT_SAMPLE.pattern, flags: DEFAULT_SAMPLE.flags },
      });
    }
  };

  const clearAll = () => {
    props.setInput({ text: "", options: { ...opts, pattern: "", replacement: "" } });
  };

  const analysis = useMemo(() => {
    if (isEscape) {
      const escaped = text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      return { error: null as string | null, matches: [] as MatchRecord[], replaced: "", splitParts: [] as string[], escaped, durationMs: 0 };
    }
    if (!pattern) {
      return { error: null as string | null, matches: [] as MatchRecord[], replaced: "", splitParts: [] as string[], escaped: "", durationMs: 0 };
    }
    const t0 = performance.now();
    let re: RegExp;
    try {
      const cleanFlags = flags.replace(/[^dgimsuvy]/g, "");
      re = new RegExp(pattern, cleanFlags);
    } catch (err) {
      return { error: (err as Error).message, matches: [] as MatchRecord[], replaced: "", splitParts: [] as string[], escaped: "", durationMs: 0 };
    }

    if (isSplitter) {
      const splitParts = text ? text.split(re) : [];
      return { error: null, matches: [], replaced: "", splitParts, escaped: "", durationMs: Math.round((performance.now() - t0) * 100) / 100 };
    }

    const matches: MatchRecord[] = [];
    const global = re.flags.includes("g") || re.flags.includes("y");
    const scan = global ? new RegExp(re.source, re.flags) : new RegExp(re.source, `${re.flags}g`);
    let m: RegExpExecArray | null;
    let guard = 0;
    while (text && (m = scan.exec(text)) && guard++ < 5000) {
      matches.push({
        index: m.index,
        end: m.index + m[0].length,
        match: m[0],
        groups: m.slice(1).map((g) => g ?? ""),
      });
      if (!global) break;
      if (m[0] === "") scan.lastIndex++;
    }
    const replaced = showReplace ? text.replace(re, replacement) : "";
    const durationMs = Math.round((performance.now() - t0) * 100) / 100;
    return { error: null, matches, replaced, splitParts: [], escaped: "", durationMs };
  }, [pattern, flags, text, replacement, showReplace, isEscape, isSplitter]);

  const highlightedNodes = useMemo(() => {
    if (!text) return null;
    if (!analysis.matches.length) return text;
    const nodes: ReactNode[] = [];
    let cursor = 0;
    analysis.matches.forEach((m, i) => {
      if (m.index < cursor) return;
      if (m.index > cursor) nodes.push(text.slice(cursor, m.index));
      if (m.end > m.index) {
        const bg = HIGHLIGHT_BG[i % HIGHLIGHT_BG.length];
        const border = HIGHLIGHT_BORDER[i % HIGHLIGHT_BORDER.length];
        nodes.push(
          <mark
            key={`${m.index}-${i}`}
            title={t("tool.regex.matchTitle", { number: i + 1, index: m.index })}
            style={{
              background: bg,
              color: "var(--ink)",
              borderBottom: `2px solid ${border}`,
              borderRadius: 4,
              padding: "0 2px",
            }}
          >
            {text.slice(m.index, m.end)}
          </mark>,
        );
      }
      cursor = m.end;
    });
    if (cursor < text.length) nodes.push(text.slice(cursor));
    return nodes;
  }, [text, analysis.matches, t]);

  const copyPayload = isEscape
    ? analysis.escaped
    : isSplitter
      ? JSON.stringify(analysis.splitParts, null, 2)
      : showReplace
        ? analysis.replaced
        : analysis.matches.map((m) => m.match).join("\n");

  const filteredLibrary = useMemo(() => {
    const q = libFilter.trim().toLowerCase();
    if (!q) return PATTERN_LIBRARY;
    return PATTERN_LIBRARY.filter((p) => t(p.name).toLowerCase().includes(q) || t(p.description).toLowerCase().includes(q));
  }, [libFilter, t]);

  return (
    <section className="feature-surface dsh-feature-surface dsh-feature-regex" aria-label="Regex Tester">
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
        <button type="button" className="btn btn--quiet btn--sm" onClick={clearAll}>
          <RotateCcw size={14} /> {t("action.clear")}
        </button>
        <button type="button" className={`chip${libraryOpen ? " is-active" : ""}`} aria-expanded={libraryOpen} onClick={() => setLibraryOpen((o) => !o)}>
          <BookOpen size={13} /> {t("tool.regex.library")}
        </button>
        <button type="button" className={`chip${cheatsheetOpen ? " is-active" : ""}`} aria-expanded={cheatsheetOpen} onClick={() => setCheatsheetOpen((o) => !o)}>
          {t("tool.regex.cheatsheet")}
        </button>
        <div style={{ marginLeft: "auto", display: "flex", gap: 6 }}>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!copyPayload}
            onClick={() => { props.copy(copyPayload); setCopied(true); window.setTimeout(() => setCopied(false), 1500); }}
          >
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? t("tool.copied") : t("action.copy")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" disabled={!props.result && !copyPayload} onClick={() => {
            if (!copyPayload) { props.download(); return; }
            const url = URL.createObjectURL(new Blob([copyPayload], { type: "text/plain;charset=utf-8" }));
            const a = document.createElement("a");
            a.href = url;
            a.download = `${props.spec.id}.txt`;
            document.body.append(a);
            a.click();
            window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
          }}>
            <Download size={14} /> {t("action.download")}
          </button>
        </div>
      </div>

      {/* Collapsible Pattern Library */}
      {libraryOpen && (
        <div className="card" style={{ padding: 14, background: "var(--card-2)", display: "grid", gap: 10 }}>
          <div style={{ display: "flex", flexWrap: "wrap", gap: 8, alignItems: "center", justifyContent: "space-between" }}>
            <strong style={{ fontSize: 13 }}>{t("tool.regex.libraryHeading")}</strong>
            <input
              className="field"
              aria-label={t("tool.regex.filterAria")}
              placeholder={t("tool.regex.filterPlaceholder")}
              value={libFilter}
              onChange={(e) => setLibFilter(e.target.value)}
              style={{ width: 200, minHeight: 32, padding: "4px 10px", fontSize: 12 }}
            />
          </div>
          <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
            {filteredLibrary.map((preset) => (
              <button
                key={preset.id}
                type="button"
                className="chip"
                title={`${t(preset.description)} (/${preset.pattern}/${preset.flags})`}
                onClick={() => applyPreset(preset)}
              >
                {t(preset.name)}
              </button>
            ))}
          </div>
        </div>
      )}

      {/* Collapsible Regex Cheatsheet */}
      {cheatsheetOpen && (
        <div className="card" style={{ padding: 14, background: "var(--card-2)", display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(220px, 1fr))", gap: 8 }}>
          {CHEATSHEET.map(([token, desc]) => (
            <div key={token} style={{ display: "flex", gap: 8, alignItems: "baseline", fontSize: 12 }}>
              <code style={{ padding: "2px 6px", borderRadius: "var(--r-key)", background: "var(--card)", border: "1px solid var(--rule)", fontFamily: "var(--font-mono)", fontWeight: 700 }}>{token}</code>
              <span className="muted">{t(desc)}</span>
            </div>
          ))}
        </div>
      )}

      {/* Pattern + Flags + Replace bar */}
      {!isEscape && (
        <div className="card" style={{ padding: 14, display: "grid", gap: 10 }}>
          <div style={{ display: "flex", flexWrap: "wrap", gap: 8, alignItems: "center" }}>
            <div style={{ flex: "1 1 320px", display: "flex", alignItems: "center", gap: 6, padding: "0 12px", border: "1px solid var(--rule-2)", borderRadius: "var(--r-box)", background: "var(--card)", minHeight: 42 }}>
              <span className="faint" style={{ fontFamily: "var(--font-mono)", fontWeight: 700 }}>/</span>
              <input
                aria-label={t("tool.regex.patternAria")}
                value={pattern}
                onChange={(e) => setOpt({ pattern: e.target.value })}
                placeholder={t("tool.regex.patternPlaceholder")}
                spellCheck={false}
                style={{ flex: 1, border: 0, background: "transparent", outline: "none", fontFamily: "var(--font-mono)", fontSize: 14 }}
              />
              <span className="faint" style={{ fontFamily: "var(--font-mono)", fontWeight: 700 }}>/{flags}</span>
            </div>

            <div style={{ display: "flex", gap: 4, flexWrap: "wrap" }} role="group" aria-label={t("tool.regex.flagsAria")}>
              {ALL_FLAGS.map(({ flag, label }) => {
                const active = flags.includes(flag);
                return (
                  <button
                    key={flag}
                    type="button"
                    className={`chip${active ? " is-active" : ""}`}
                    aria-pressed={active}
                    title={`${t(label)} (${flag})`}
                    onClick={() => toggleFlag(flag)}
                    style={{ minHeight: 36, minWidth: 36, padding: "0 10px", fontFamily: "var(--font-mono)" }}
                  >
                    {flag}
                  </button>
                );
              })}
            </div>

            {!isSplitter && !isExtractor && (
              <button
                type="button"
                className={`chip${showReplace ? " is-active" : ""}`}
                aria-pressed={showReplace}
                onClick={() => setShowReplace((s) => !s)}
              >
                {t("tool.regex.replace")}
              </button>
            )}
          </div>

          {showReplace && !isSplitter && !isExtractor && (
            <div style={{ display: "flex", gap: 8, alignItems: "center" }}>
              <label className="micro" htmlFor="regex-replace-input">{t("tool.regex.replaceWith")}</label>
              <input
                id="regex-replace-input"
                className="field"
                value={replacement}
                onChange={(e) => setOpt({ replacement: e.target.value })}
                placeholder={t("tool.regex.replacePlaceholder")}
                spellCheck={false}
                style={{ flex: 1, minHeight: 36, fontFamily: "var(--font-mono)", fontSize: 13 }}
              />
            </div>
          )}

          {(analysis.error || props.error) && (
            <div className="output-error card" role="alert" style={{ padding: 10 }}>
              <strong style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
                <AlertCircle size={14} /> {t("tool.regex.invalidPattern")}
              </strong>
              <p className="muted">{analysis.error || props.error}</p>
            </div>
          )}
        </div>
      )}

      {/* Split-pane test text + match output */}
      <div className="generic-surface">
        <div className="pane" style={{ minHeight: 340 }}>
          <div className="pane__head" style={{ marginBottom: 10 }}>
            <div><span className="micro">{t("tool.input")}</span><strong>{isEscape ? t("tool.regex.literalText") : t("tool.regex.testString")}</strong></div>
            <span className="micro tnum">{t("tool.regex.chars", { count: text.length })}</span>
          </div>
          <textarea
            className="field tool-textarea"
            aria-label={t("tool.regex.testTextAria")}
            value={text}
            onChange={(e) => props.setInput({ text: e.target.value })}
            placeholder={t("tool.regex.testPlaceholder")}
            spellCheck={false}
            rows={11}
          />
        </div>

        <div className="pane pane--output" style={{ minHeight: 340 }}>
          <div className="pane__head" style={{ marginBottom: 10 }}>
            <div>
              <span className="micro">{t("tool.regex.liveResult")}</span>
              <strong className="tnum">
                {isEscape
                  ? t("tool.regex.escapedPattern")
                  : isSplitter
                    ? t("tool.regex.partsCount", { count: analysis.splitParts.length, ms: analysis.durationMs })
                    : analysis.matches.length === 1 ? t("tool.regex.matchOne", { count: analysis.matches.length, ms: analysis.durationMs }) : t("tool.regex.matchMany", { count: analysis.matches.length, ms: analysis.durationMs })}
              </strong>
            </div>
          </div>

          {isEscape ? (
            <pre className="dsh-feature-text" style={{ flex: 1 }}>{analysis.escaped || t("tool.regex.escapeEmpty")}</pre>
          ) : isSplitter ? (
            <pre className="dsh-feature-text" style={{ flex: 1 }}>{JSON.stringify(analysis.splitParts, null, 2)}</pre>
          ) : (
            <div style={{ display: "grid", gap: 12 }}>
              {/* Color-coded inline highlights */}
              <div
                className="card"
                aria-label={t("tool.regex.highlightedAria")}
                style={{
                  padding: 14,
                  minHeight: 120,
                  maxHeight: 220,
                  overflow: "auto",
                  background: "var(--card)",
                  fontFamily: "var(--font-mono)",
                  fontSize: 13,
                  lineHeight: 1.7,
                  whiteSpace: "pre-wrap",
                  wordBreak: "break-word",
                }}
              >
                {highlightedNodes || <span className="muted">{t("tool.regex.highlightEmpty")}</span>}
              </div>

              {showReplace && (
                <div style={{ display: "grid", gap: 6 }}>
                  <span className="micro">{t("tool.regex.replacedOutput")}</span>
                  <pre className="dsh-feature-text" style={{ minHeight: 90, maxHeight: 180 }}>{analysis.replaced}</pre>
                </div>
              )}

              {/* Capture group breakdown */}
              <div style={{ display: "grid", gap: 6 }}>
                <span className="micro">{t("tool.regex.groupsHeading", { count: analysis.matches.length })}</span>
                {analysis.matches.length === 0 ? (
                  <p className="muted" style={{ fontSize: 13 }}>{t("tool.regex.noMatches")}</p>
                ) : (
                  <ol style={{ display: "grid", gap: 6, maxHeight: 220, overflow: "auto" }}>
                    {analysis.matches.slice(0, 100).map((m, i) => (
                      <li
                        key={`${m.index}-${i}`}
                        className="card"
                        style={{ padding: "8px 10px", borderRadius: "var(--r-key)", display: "grid", gap: 4, fontSize: 12, fontFamily: "var(--font-mono)" }}
                      >
                        <div style={{ display: "flex", justifyContent: "space-between", gap: 8 }}>
                          <span>
                            <strong style={{ color: "var(--accent-ink)" }}>#{i + 1}</strong>{" "}
                            <span style={{ fontWeight: 600 }}>{JSON.stringify(m.match)}</span>
                          </span>
                          <span className="micro tnum">{t("tool.regex.indexRange", { start: m.index, end: m.end })}</span>
                        </div>
                        {m.groups.length > 0 && (
                          <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
                            {m.groups.map((g, gi) => (
                              <span key={gi} className="chip" style={{ minHeight: 24, fontSize: 11, padding: "0 8px" }}>
                                <span className="faint">${gi + 1}</span> {g === "" ? '""' : g}
                              </span>
                            ))}
                          </div>
                        )}
                      </li>
                    ))}
                  </ol>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

(RegexTesterSurface as FeatureSurface).managesOptions = true;
registerSurface("regex-tester", RegexTesterSurface, { managesOptions: true });
export default RegexTesterSurface;
