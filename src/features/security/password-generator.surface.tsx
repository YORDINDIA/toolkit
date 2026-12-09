// Custom surface for all generator aliases (password, passphrase, string,
// secret, hex, base64, PIN).
import { useState } from "react";
import { Check, Copy, Download, RefreshCw, ShieldCheck } from "lucide-react";
import { registerSurface, type FeatureSurface, type FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

const MODES = [
  ["password", "tool.option.password"],
  ["passphrase", "tool.secret.modePassphrase"],
  ["string", "tool.secret.modeString"],
  ["secret", "tool.secret.modeSecret"],
  ["hex", "tool.secret.modeHex"],
  ["base64", "tool.secret.modeBase64"],
  ["pin", "tool.secret.modePin"],
] as const;

function PasswordGeneratorSurface({ t: translate, ...props }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const opts = (props.input.options ?? {}) as Record<string, unknown>;
  const mode = String(opts.mode ?? props.spec.preset?.mode ?? "password");
  const setOpt = (key: string, value: unknown) => props.setInput({ options: { ...opts, mode, [key]: value } });

  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  const markCopied = (key: string) => {
    setCopiedKey(key);
    window.setTimeout(() => setCopiedKey((c) => (c === key ? null : c)), 1500);
  };

  const entropyBits = Number(props.result?.metadata?.entropyBits ?? 0);
  const strength = String(props.result?.metadata?.strength ?? "");
  const strengthPct = Math.min(100, Math.max(8, Math.round((entropyBits / 128) * 100)));
  const strengthColor =
    entropyBits < 40 ? "var(--danger)"
      : entropyBits < 60 ? "var(--primary)"
        : entropyBits < 80 ? "var(--local)"
          : "var(--success)";

  const lines = (props.result?.text ?? "").split("\n").filter(Boolean);

  const downloadOutput = () => {
    if (!props.result?.text) {
      props.download();
      return;
    }
    const blob = new Blob([props.result.text], { type: "text/plain;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${props.spec.id}.txt`;
    document.body.append(a);
    a.click();
    window.setTimeout(() => { URL.revokeObjectURL(url); a.remove(); }, 1000);
  };

  return (
    <section className="feature-surface generator-surface" data-qa="feature-secret" aria-label={t("tool.secret.studioLabel")}>
      <div className="pane__head" style={{ marginBottom: 4 }}>
        <div>
          <span className="micro">WebCrypto CSPRNG</span>
          <strong>{t("tool.secret.studioTitle")}</strong>
        </div>
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
          <button type="button" className="btn btn--primary btn--sm" onClick={props.run} disabled={props.status === "running"}>
            <RefreshCw size={14} /> {t("action.generate")}
          </button>
          <button
            type="button"
            className="btn btn--quiet btn--sm"
            disabled={!props.result?.text}
            onClick={() => { props.copy(props.result?.text); markCopied("all"); }}
          >
            {copiedKey === "all" ? <Check size={14} /> : <Copy size={14} />}
            {copiedKey === "all" ? t("tool.copied") : t("action.copy")}
          </button>
          <button type="button" className="btn btn--quiet btn--sm" disabled={!props.result?.text} onClick={downloadOutput}>
            <Download size={14} /> {t("action.download")}
          </button>
        </div>
      </div>

      {/* Mode tabs */}
      <div className="pane__tabs" role="tablist" aria-label={t("tool.secret.modeAria")} style={{ marginBottom: 0, flexWrap: "wrap" }}>
        {MODES.map(([value, label]) => (
          <button
            key={value}
            type="button"
            role="tab"
            aria-selected={mode === value}
            className={mode === value ? "is-active" : ""}
            onClick={() => setOpt("mode", value)}
          >
            {t(label)}
          </button>
        ))}
      </div>

      <div className="generic-surface">
        {/* Options card */}
        <div className="pane" style={{ minHeight: 280, gap: 14 }}>
          <div className="pane__head" style={{ marginBottom: 0 }}>
            <div><span className="micro">{t("nav.settings")}</span><strong>{t(MODES.find(([v]) => v === mode)?.[1] ?? mode)}</strong></div>
          </div>

          {mode === "password" && (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="option-field">
                <div style={{ display: "flex", justifyContent: "space-between" }}>
                  <label className="option-label" htmlFor="pw-length">{t("tool.secret.length")}</label>
                  <span className="micro tnum">{t("tool.charCount", { count: Number(opts.length ?? 20) })}</span>
                </div>
                <div className="option-range">
                  <input
                    id="pw-length"
                    type="range"
                    min={4}
                    max={128}
                    value={Math.min(128, Number(opts.length ?? 20))}
                    onChange={(e) => setOpt("length", Number(e.target.value))}
                  />
                  <input
                    className="field tnum"
                    aria-label={t("tool.secret.lengthNumberAria")}
                    type="number"
                    min={4}
                    max={256}
                    value={Number(opts.length ?? 20)}
                    onChange={(e) => setOpt("length", Number(e.target.value))}
                  />
                </div>
              </div>

              <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
                {[
                  ["lower", "a–z", opts.lower !== false],
                  ["upper", "A–Z", opts.upper !== false],
                  ["digits", "0–9", opts.digits !== false],
                  ["symbols", "!@#$", opts.symbols === true],
                  ["avoidAmbiguous", t("tool.secret.noLookAlikes"), opts.avoidAmbiguous === true],
                ].map(([key, label, active]) => (
                  <button
                    key={String(key)}
                    type="button"
                    className={`chip${active ? " is-active" : ""}`}
                    aria-pressed={Boolean(active)}
                    onClick={() => setOpt(String(key), !active)}
                  >
                    {String(label)}
                  </button>
                ))}
              </div>
            </div>
          )}

          {mode === "passphrase" && (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="option-field">
                <label className="option-label" htmlFor="pp-words">{t("tool.secret.words")}</label>
                <input
                  id="pp-words"
                  className="field tnum"
                  type="number"
                  min={2}
                  max={20}
                  value={Number(opts.words ?? 4)}
                  onChange={(e) => setOpt("words", Number(e.target.value))}
                />
              </div>
              <div className="option-field">
                <label className="option-label" htmlFor="pp-sep">{t("tool.secret.separator")}</label>
                <input
                  id="pp-sep"
                  className="field"
                  type="text"
                  value={String(opts.separator ?? "-")}
                  onChange={(e) => setOpt("separator", e.target.value)}
                />
              </div>
              <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
                <button
                  type="button"
                  className={`chip${opts.capitalize === true ? " is-active" : ""}`}
                  aria-pressed={opts.capitalize === true}
                  onClick={() => setOpt("capitalize", !(opts.capitalize === true))}
                >
                  {t("tool.secret.capitalize")}
                </button>
                <button
                  type="button"
                  className={`chip${opts.addDigit === true ? " is-active" : ""}`}
                  aria-pressed={opts.addDigit === true}
                  onClick={() => setOpt("addDigit", !(opts.addDigit === true))}
                >
                  {t("tool.secret.appendDigit")}
                </button>
              </div>
            </div>
          )}

          {(mode === "secret" || mode === "hex" || mode === "base64") && (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="option-field">
                <label className="option-label" htmlFor="sec-bytes">{t("tool.secret.randomBytes")}</label>
                <input
                  id="sec-bytes"
                  className="field tnum"
                  type="number"
                  min={1}
                  max={128}
                  value={Number(opts.bytes ?? 32)}
                  onChange={(e) => setOpt("bytes", Number(e.target.value))}
                />
              </div>
              {mode === "secret" && (
                <div className="option-field">
                  <label className="option-label" htmlFor="sec-encoding">{t("tool.secret.encoding")}</label>
                  <select
                    id="sec-encoding"
                    className="field"
                    value={String(opts.encoding ?? "base64url")}
                    onChange={(e) => setOpt("encoding", e.target.value)}
                  >
                    <option value="base64url">Base64URL</option>
                    <option value="hex">Hex</option>
                  </select>
                </div>
              )}
            </div>
          )}

          {(mode === "pin" || mode === "string") && (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="option-field">
                <label className="option-label" htmlFor="str-length">{t("tool.secret.length")}</label>
                <input
                  id="str-length"
                  className="field tnum"
                  type="number"
                  min={mode === "pin" ? 3 : 8}
                  max={mode === "pin" ? 16 : 256}
                  value={Number(opts.length ?? (mode === "pin" ? 6 : 32))}
                  onChange={(e) => setOpt("length", Number(e.target.value))}
                />
              </div>
              {mode === "string" && (
                <div className="option-field">
                  <label className="option-label" htmlFor="str-charset">{t("tool.secret.charset")}</label>
                  <input
                    id="str-charset"
                    className="field"
                    type="text"
                    value={String(opts.charset ?? "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-")}
                    onChange={(e) => setOpt("charset", e.target.value)}
                    style={{ fontFamily: "var(--font-mono)", fontSize: 12 }}
                  />
                </div>
              )}
            </div>
          )}

          <div className="option-field">
            <label className="option-label" htmlFor="pw-count">{t("tool.secret.howMany")}</label>
            <input
              id="pw-count"
              className="field tnum"
              type="number"
              min={1}
              max={50}
              value={Number(opts.howMany ?? 1)}
              onChange={(e) => setOpt("howMany", Number(e.target.value))}
            />
          </div>
        </div>

        {/* Result pane */}
        <div className="pane pane--output" style={{ minHeight: 280 }}>
          <div className="pane__head" style={{ marginBottom: 10 }}>
            <div><span className="micro">{t("tool.secret.generatedOutput")}</span><strong>{props.result ? strength || t("status.ready") : t("tool.secret.clickGenerate")}</strong></div>
            <span className="chip" style={{ minHeight: 24, fontSize: 10, color: "var(--local-ink)", background: "var(--local-soft)" }}>
              <ShieldCheck size={12} /> {t("tool.secret.localCsprng")}
            </span>
          </div>

          {props.error && (
            <div className="output-error card" role="alert" style={{ marginBottom: 10 }}>
              <strong>{t("tool.secret.generationFailed")}</strong>
              <p className="muted">{props.error}</p>
            </div>
          )}

          {props.result ? (
            <div className="surface-result" style={{ display: "grid", gap: 12 }}>
              <div style={{ display: "grid", gap: 6 }}>
                <p className="micro tnum" style={{ color: "var(--ink-2)" }}>
                  {t("tool.secret.entropy", { strength, entropyBits })}
                </p>
                <div className="progress-track">
                  <div className="progress-fill" style={{ width: `${strengthPct}%`, background: strengthColor }} />
                </div>
              </div>

              <pre
                className="dsh-feature-text"
                style={{
                  minHeight: 80,
                  maxHeight: 280,
                  fontSize: lines.length === 1 ? 16 : 13,
                  fontWeight: lines.length === 1 ? 600 : 400,
                }}
              >
                {props.result.text}
              </pre>

              {lines.length > 1 && (
                <div style={{ display: "grid", gap: 4, maxHeight: 160, overflow: "auto" }}>
                  {lines.slice(0, 12).map((line, i) => (
                    <div key={i} style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 8, padding: "4px 8px", borderRadius: "var(--r-key)", background: "var(--inset)", fontFamily: "var(--font-mono)", fontSize: 12 }}>
                      <span style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{line}</span>
                      <button
                        type="button"
                        className="btn btn--quiet btn--sm"
                        style={{ minHeight: 24, padding: "0 8px", fontSize: 11 }}
                        onClick={() => { props.copy(line); markCopied(`line-${i}`); }}
                      >
                        {copiedKey === `line-${i}` ? t("tool.copied") : t("action.copy")}
                      </button>
                    </div>
                  ))}
                </div>
              )}

              {props.result.notice && <p className="output-notice" style={{ marginBottom: 0 }}>{props.result.notice}</p>}
            </div>
          ) : (
            <div className="pane__placeholder">
              <strong className="muted">{t("tool.secret.zeroKnowledge")}</strong>
              <p className="muted">{t("tool.secret.usesPrefix")} <code>crypto.getRandomValues</code> {t("tool.secret.usesSuffix")}</p>
              <button type="button" className="btn btn--primary btn--sm" onClick={props.run}>
                <RefreshCw size={14} /> {t("action.generate")}
              </button>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

(PasswordGeneratorSurface as FeatureSurface).managesOptions = true;
registerSurface("password-generator", PasswordGeneratorSurface, { managesOptions: true });
export default PasswordGeneratorSurface;
