import { useEffect, useMemo, useRef, useState } from "react";
import { Download, Music, Play, Radio, Square, Volume2 } from "lucide-react";
import type { FeatureSurface, FeatureSurfaceProps } from "../../core/ui-contract";
import { t as coreT } from "../../core/i18n";

type AudioMode = "tone-generator" | "noise-generator" | "metronome" | "frequency-sweep" | "binaural-beats" | "dtmf-generator";

const DTMF_ROWS = [697, 770, 852, 941];
const DTMF_COLS = [1209, 1336, 1477, 1633];
const DTMF_KEYS: Array<{ key: string; row: number; col: number }> = [
  { key: "1", row: 0, col: 0 }, { key: "2", row: 0, col: 1 }, { key: "3", row: 0, col: 2 }, { key: "A", row: 0, col: 3 },
  { key: "4", row: 1, col: 0 }, { key: "5", row: 1, col: 1 }, { key: "6", row: 1, col: 2 }, { key: "B", row: 1, col: 3 },
  { key: "7", row: 2, col: 0 }, { key: "8", row: 2, col: 1 }, { key: "9", row: 2, col: 2 }, { key: "C", row: 2, col: 3 },
  { key: "*", row: 3, col: 0 }, { key: "0", row: 3, col: 1 }, { key: "#", row: 3, col: 2 }, { key: "D", row: 3, col: 3 },
];

const NOISE_LABEL_KEYS: Record<"white" | "pink" | "brown", string> = {
  white: "tool.tone.whiteNoise",
  pink: "tool.tone.pinkNoise",
  brown: "tool.tone.brownNoise",
};

function resolveAudioMode(specId: string, presetMode?: unknown): AudioMode {
  const m = String(presetMode ?? specId);
  const valid: AudioMode[] = ["tone-generator", "noise-generator", "metronome", "frequency-sweep", "binaural-beats", "dtmf-generator"];
  return valid.includes(m as AudioMode) ? (m as AudioMode) : "tone-generator";
}

function ToneGeneratorSurface({ spec, input, result, status, error, setInput, run, download, t: translate }: FeatureSurfaceProps) {
  const t = translate ?? ((key: string, vars?: Record<string, string | number>) => coreT(key, "en", vars));
  const mode = resolveAudioMode(spec.id, spec.preset?.mode);

  // Tone
  const [frequency, setFrequency] = useState(440);
  const [waveform, setWaveform] = useState<"sine" | "square" | "saw" | "triangle">("sine");
  const [amplitude, setAmplitude] = useState(0.45);
  const [duration, setDuration] = useState(mode === "binaural-beats" ? 15 : mode === "noise-generator" ? 5 : 2);

  // Noise
  const [noiseKind, setNoiseKind] = useState<"white" | "pink" | "brown">("white");

  // Metronome
  const [bpm, setBpm] = useState(120);
  const [beats, setBeats] = useState(16);
  const [accentEvery, setAccentEvery] = useState(4);
  const [activeBeat, setActiveBeat] = useState(-1);

  // Sweep
  const [sweepStart, setSweepStart] = useState(100);
  const [sweepEnd, setSweepEnd] = useState(4000);
  const [sweepLog, setSweepLog] = useState(true);

  // Binaural
  const [leftFreq, setLeftFreq] = useState(200);
  const [beatFreq, setBeatFreq] = useState(10);

  // DTMF
  const [digits, setDigits] = useState("1234567890#");
  const [toneSec, setToneSec] = useState(0.18);
  const [gapSec, setGapSec] = useState(0.08);

  const [playing, setPlaying] = useState(false);
  const audioCtxRef = useRef<AudioContext | null>(null);
  const oscRef = useRef<OscillatorNode | null>(null);
  const gainRef = useRef<GainNode | null>(null);
  const timerRef = useRef<number | null>(null);

  const stopLive = () => {
    if (timerRef.current !== null) {
      window.clearInterval(timerRef.current);
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
    }
    try { oscRef.current?.stop(); } catch { /* already stopped */ }
    oscRef.current = null;
    gainRef.current = null;
    if (audioCtxRef.current) {
      void audioCtxRef.current.close();
      audioCtxRef.current = null;
    }
    setPlaying(false);
    setActiveBeat(-1);
  };

  useEffect(() => () => stopLive(), []);

  useEffect(() => {
    stopLive();
    if (mode === "binaural-beats") setDuration(15);
    else if (mode === "noise-generator") setDuration(5);
    else if (mode === "frequency-sweep") setDuration(5);
    else setDuration(2);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [spec.id]);

  // Keep ToolWorkspace options synced
  useEffect(() => {
    const base: Record<string, unknown> = { ...(input.options ?? {}), mode };
    if (mode === "tone-generator") Object.assign(base, { frequency, duration, waveform, amplitude });
    else if (mode === "noise-generator") Object.assign(base, { kind: noiseKind, duration });
    else if (mode === "metronome") Object.assign(base, { bpm, beats, accentEvery });
    else if (mode === "frequency-sweep") Object.assign(base, { start: sweepStart, end: sweepEnd, duration, logarithmic: sweepLog, amplitude });
    else if (mode === "binaural-beats") Object.assign(base, { leftFrequency: leftFreq, beatFrequency: beatFreq, duration, amplitude });
    else if (mode === "dtmf-generator") Object.assign(base, { digits, toneSeconds: toneSec, gapSeconds: gapSec });
    setInput({ options: base });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [mode, frequency, waveform, amplitude, duration, noiseKind, bpm, beats, accentEvery, sweepStart, sweepEnd, sweepLog, leftFreq, beatFreq, digits, toneSec, gapSec]);

  // Live update for tone oscillator while playing
  useEffect(() => {
    if (!playing || mode !== "tone-generator" || !oscRef.current || !gainRef.current || !audioCtxRef.current) return;
    oscRef.current.frequency.setTargetAtTime(frequency, audioCtxRef.current.currentTime, 0.02);
    oscRef.current.type = waveform === "saw" ? "sawtooth" : waveform;
    gainRef.current.gain.setTargetAtTime(amplitude * 0.4, audioCtxRef.current.currentTime, 0.02);
  }, [playing, mode, frequency, waveform, amplitude]);

  const audioUrl = useMemo(() => {
    const file = result?.files?.[0];
    return file ? URL.createObjectURL(file.blob) : "";
  }, [result]);

  useEffect(() => () => { if (audioUrl) URL.revokeObjectURL(audioUrl); }, [audioUrl]);

  const getAudioCtx = () => {
    const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!Ctx) throw new Error("Web Audio API is unavailable in this browser.");
    const ctx = new Ctx();
    audioCtxRef.current = ctx;
    return ctx;
  };

  const playDtmfKey = (keyChar: string, playDur = 0.16) => {
    const entry = DTMF_KEYS.find((k) => k.key === keyChar.toUpperCase());
    if (!entry) return;
    try {
      const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      if (!Ctx) return;
      const ctx = audioCtxRef.current ?? new Ctx();
      if (!audioCtxRef.current) audioCtxRef.current = ctx;
      const now = ctx.currentTime;
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.001, now);
      g.gain.exponentialRampToValueAtTime(0.18, now + 0.01);
      g.gain.exponentialRampToValueAtTime(0.0001, now + playDur);
      g.connect(ctx.destination);
      const o1 = ctx.createOscillator();
      const o2 = ctx.createOscillator();
      o1.frequency.value = DTMF_ROWS[entry.row];
      o2.frequency.value = DTMF_COLS[entry.col];
      o1.connect(g);
      o2.connect(g);
      o1.start(now);
      o2.start(now);
      o1.stop(now + playDur + 0.02);
      o2.stop(now + playDur + 0.02);
    } catch {
      /* ignore */
    }
  };

  const togglePlay = () => {
    if (playing) {
      stopLive();
      return;
    }
    const ctx = getAudioCtx();
    setPlaying(true);

    if (mode === "tone-generator") {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = waveform === "saw" ? "sawtooth" : waveform;
      osc.frequency.value = frequency;
      gain.gain.value = amplitude * 0.4;
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      oscRef.current = osc;
      gainRef.current = gain;
      return;
    }

    if (mode === "noise-generator") {
      const len = ctx.sampleRate * 2;
      const buffer = ctx.createBuffer(1, len, ctx.sampleRate);
      const out = buffer.getChannelData(0);
      let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0, prev = 0;
      for (let i = 0; i < len; i += 1) {
        const w = Math.random() * 2 - 1;
        if (noiseKind === "pink") {
          b0 = 0.99886 * b0 + w * 0.0555179;
          b1 = 0.99332 * b1 + w * 0.0750759;
          b2 = 0.969 * b2 + w * 0.153852;
          b3 = 0.8665 * b3 + w * 0.3104856;
          b4 = 0.55 * b4 + w * 0.5329522;
          b5 = -0.7616 * b5 - w * 0.016898;
          out[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.08;
          b6 = w * 0.115926;
        } else if (noiseKind === "brown") {
          prev = (prev + 0.02 * w) / 1.02;
          out[i] = prev * 2.2;
        } else {
          out[i] = w * 0.25;
        }
      }
      const src = ctx.createBufferSource();
      src.buffer = buffer;
      src.loop = true;
      src.connect(ctx.destination);
      src.start();
      return;
    }

    if (mode === "metronome") {
      let count = 0;
      const fireClick = () => {
        const idx = count % accentEvery;
        setActiveBeat(idx);
        const accent = (count + 1) % accentEvery === 0;
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.frequency.value = accent ? 1600 : 1000;
        const now = ctx.currentTime;
        g.gain.setValueAtTime(accent ? 0.45 : 0.25, now);
        g.gain.exponentialRampToValueAtTime(0.001, now + 0.05);
        osc.connect(g);
        g.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + 0.06);
        count += 1;
      };
      fireClick();
      timerRef.current = window.setInterval(fireClick, (60 / bpm) * 1000);
      return;
    }

    if (mode === "frequency-sweep") {
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      const now = ctx.currentTime;
      osc.frequency.setValueAtTime(Math.max(20, sweepStart), now);
      if (sweepLog) {
        osc.frequency.exponentialRampToValueAtTime(Math.max(21, sweepEnd), now + duration);
      } else {
        osc.frequency.linearRampToValueAtTime(Math.max(21, sweepEnd), now + duration);
      }
      gain.gain.value = amplitude * 0.35;
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(now);
      osc.stop(now + duration);
      oscRef.current = osc;
      timerRef.current = window.setTimeout(() => stopLive(), duration * 1000 + 80);
      return;
    }

    if (mode === "binaural-beats") {
      const merger = ctx.createChannelMerger(2);
      const gain = ctx.createGain();
      gain.gain.value = amplitude * 0.35;
      const oL = ctx.createOscillator();
      const oR = ctx.createOscillator();
      oL.frequency.value = leftFreq;
      oR.frequency.value = leftFreq + beatFreq;
      oL.connect(merger, 0, 0);
      oR.connect(merger, 0, 1);
      merger.connect(gain);
      gain.connect(ctx.destination);
      oL.start();
      oR.start();
      oscRef.current = oL;
      return;
    }

    if (mode === "dtmf-generator") {
      const chars = [...digits.toUpperCase()].filter((c) => DTMF_KEYS.some((k) => k.key === c));
      if (!chars.length) {
        stopLive();
        return;
      }
      let idx = 0;
      const stepMs = (toneSec + gapSec) * 1000;
      const playNext = () => {
        if (idx >= chars.length) {
          stopLive();
          return;
        }
        playDtmfKey(chars[idx], toneSec);
        idx += 1;
      };
      playNext();
      timerRef.current = window.setInterval(playNext, stepMs);
    }
  };

  return (
    <section className="feature-surface tone-generator" aria-label={t("tool.tone.studioLabel")}>
      <div className="generic-surface">
        <div className="pane pane--input" style={{ gap: 14 }}>
          <div className="pane__head" style={{ marginBottom: 0 }}>
            <div>
              <span className="micro">{t("tool.tone.webAudioSynth")}</span>
              <strong>{spec.name}</strong>
            </div>
            <button type="button" className={`btn ${playing ? "btn--danger" : "btn--primary"} btn--sm`} onClick={togglePlay}>
              {playing ? <><Square size={14} /> {t("tool.tone.stop")}</> : <><Play size={14} /> {t("tool.tone.playLive")}</>}
            </button>
          </div>

          {mode === "tone-generator" && (
            <div style={{ display: "grid", gap: 12 }}>
              <label className="option-field">
                <span className="option-label" style={{ display: "flex", justifyContent: "space-between" }}>
                  <span>{t("tool.tone.frequency")}</span>
                  <span className="micro tnum">{frequency} Hz</span>
                </span>
                <input type="range" min={20} max={4000} step={1} value={frequency} onChange={(e) => setFrequency(Number(e.target.value))} />
                <input type="number" className="field tnum" min={20} max={20000} value={frequency} onChange={(e) => setFrequency(Number(e.target.value) || 440)} />
              </label>

              <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
                {[261.63, 329.63, 440, 523.25, 1000].map((hz) => (
                  <button key={hz} type="button" className="chip tnum" onClick={() => setFrequency(Math.round(hz))}>
                    {Math.round(hz)} Hz
                  </button>
                ))}
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
                <label className="option-field">
                  <span className="option-label">{t("tool.tone.waveform")}</span>
                  <select className="field" value={waveform} onChange={(e) => setWaveform(e.target.value as typeof waveform)}>
                    <option value="sine">{t("tool.tone.sine")}</option>
                    <option value="square">{t("tool.tone.square")}</option>
                    <option value="saw">{t("tool.tone.sawtooth")}</option>
                    <option value="triangle">{t("tool.tone.triangle")}</option>
                  </select>
                </label>
                <label className="option-field">
                  <span className="option-label">{t("tool.tone.wavDurationS")}</span>
                  <input type="number" className="field tnum" min={0.1} max={60} step={0.5} value={duration} onChange={(e) => setDuration(Number(e.target.value) || 2)} />
                </label>
              </div>

              <label className="option-field">
                <span className="option-label">{t("tool.tone.amplitudePercent", { percent: Math.round(amplitude * 100) })}</span>
                <input type="range" min={0.05} max={1} step={0.05} value={amplitude} onChange={(e) => setAmplitude(Number(e.target.value))} />
              </label>
            </div>
          )}

          {mode === "noise-generator" && (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="pane__tabs" style={{ marginBottom: 0 }}>
                {(["white", "pink", "brown"] as const).map((k) => (
                  <button key={k} type="button" className={noiseKind === k ? "is-active" : ""} onClick={() => setNoiseKind(k)}>
                    {t(NOISE_LABEL_KEYS[k])}
                  </button>
                ))}
              </div>
              <label className="option-field">
                <span className="option-label">{t("tool.tone.wavDurationLong")}</span>
                <input type="number" className="field tnum" min={0.5} max={120} step={0.5} value={duration} onChange={(e) => setDuration(Number(e.target.value) || 5)} />
              </label>
            </div>
          )}

          {mode === "metronome" && (
            <div style={{ display: "grid", gap: 14 }}>
              <label className="option-field">
                <span className="option-label" style={{ display: "flex", justifyContent: "space-between" }}>
                  <span>{t("tool.tone.tempo")}</span>
                  <span className="micro tnum">{bpm} BPM</span>
                </span>
                <input type="range" min={30} max={260} value={bpm} onChange={(e) => setBpm(Number(e.target.value))} />
              </label>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
                <label className="option-field">
                  <span className="option-label">{t("tool.tone.accentEvery")}</span>
                  <input type="number" className="field tnum" min={1} max={16} value={accentEvery} onChange={(e) => setAccentEvery(Math.max(1, Number(e.target.value) || 4))} />
                </label>
                <label className="option-field">
                  <span className="option-label">{t("tool.tone.wavBeats")}</span>
                  <input type="number" className="field tnum" min={1} max={256} value={beats} onChange={(e) => setBeats(Math.max(1, Number(e.target.value) || 16))} />
                </label>
              </div>
              <div style={{ display: "flex", gap: 8, justifyContent: "center", padding: 12 }} className="card">
                {Array.from({ length: accentEvery }, (_, i) => (
                  <span
                    key={i}
                    style={{
                      width: 18,
                      height: 18,
                      borderRadius: "50%",
                      background: activeBeat === i ? (i === accentEvery - 1 ? "var(--primary)" : "var(--local)") : "var(--inset)",
                      border: "1px solid var(--rule-2)",
                      transition: "background 0.08s ease",
                    }}
                  />
                ))}
              </div>
            </div>
          )}

          {mode === "frequency-sweep" && (
            <div style={{ display: "grid", gap: 10 }}>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
                <label className="option-field"><span className="option-label">{t("tool.tone.startHz")}</span><input type="number" className="field tnum" min={20} max={19999} value={sweepStart} onChange={(e) => setSweepStart(Number(e.target.value) || 100)} /></label>
                <label className="option-field"><span className="option-label">{t("tool.tone.endHz")}</span><input type="number" className="field tnum" min={21} max={20000} value={sweepEnd} onChange={(e) => setSweepEnd(Number(e.target.value) || 4000)} /></label>
              </div>
              <label className="option-field"><span className="option-label">{t("tool.tone.durationSeconds")}</span><input type="number" className="field tnum" min={0.5} max={60} step={0.5} value={duration} onChange={(e) => setDuration(Number(e.target.value) || 5)} /></label>
              <label className="check">
                <input type="checkbox" checked={sweepLog} onChange={(e) => setSweepLog(e.target.checked)} />
                <span>{t("tool.tone.logSweep")}</span>
              </label>
            </div>
          )}

          {mode === "binaural-beats" && (
            <div style={{ display: "grid", gap: 10 }}>
              <label className="option-field"><span className="option-label">{t("tool.tone.baseLeftEar")}</span><input type="number" className="field tnum" min={20} max={2000} value={leftFreq} onChange={(e) => setLeftFreq(Number(e.target.value) || 200)} /></label>
              <label className="option-field"><span className="option-label">{t("tool.tone.beatDifferenceRight", { frequency: leftFreq + beatFreq })}</span><input type="range" min={0.5} max={40} step={0.5} value={beatFreq} onChange={(e) => setBeatFreq(Number(e.target.value))} /></label>
              <label className="option-field"><span className="option-label">{t("tool.tone.wavDurationS")}</span><input type="number" className="field tnum" min={1} max={120} value={duration} onChange={(e) => setDuration(Number(e.target.value) || 15)} /></label>
            </div>
          )}

          {mode === "dtmf-generator" && (
            <div style={{ display: "grid", gap: 12 }}>
              <label className="option-field">
                <span className="option-label">{t("tool.tone.digits")}</span>
                <input type="text" className="field tnum" value={digits} onChange={(e) => setDigits(e.target.value)} />
              </label>
              <div style={{ display: "grid", gridTemplateColumns: "repeat(4, 1fr)", gap: 8 }}>
                {DTMF_KEYS.map((k) => (
                  <button
                    key={k.key}
                    type="button"
                    className="btn btn--quiet btn--sm tnum"
                    onClick={() => {
                      playDtmfKey(k.key);
                      setDigits((d) => d + k.key);
                    }}
                  >
                    {k.key}
                  </button>
                ))}
              </div>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10 }}>
                <label className="option-field"><span className="option-label">{t("tool.tone.toneS")}</span><input type="number" className="field tnum" min={0.02} max={2} step={0.02} value={toneSec} onChange={(e) => setToneSec(Number(e.target.value) || 0.2)} /></label>
                <label className="option-field"><span className="option-label">{t("tool.tone.gapS")}</span><input type="number" className="field tnum" min={0} max={2} step={0.02} value={gapSec} onChange={(e) => setGapSec(Number(e.target.value) || 0.1)} /></label>
              </div>
            </div>
          )}

          <div className="pane__actions" style={{ marginTop: "auto" }}>
            <button type="button" className="btn btn--primary" disabled={status === "running"} onClick={run}>
              <Music size={15} /> {t("tool.tone.renderWav")}
            </button>
          </div>
        </div>

        <div className="pane pane--output" aria-live="polite">
          <div className="pane__head">
            <div>
              <span className="micro">{t("action.export")}</span>
              <strong>{audioUrl ? t("tool.tone.wavReady") : t("tool.tone.liveAudioWav")}</strong>
            </div>
            {result?.files?.[0] && (
              <button type="button" className="btn btn--primary btn--sm" onClick={() => download(0)}>
                <Download size={14} /> {t("tool.tone.downloadWav")}
              </button>
            )}
          </div>

          {error && (
            <div className="output-error card">
              <strong>{t("tool.tone.audioError")}</strong>
              <p className="muted">{error}</p>
            </div>
          )}

          {audioUrl ? (
            <div style={{ display: "grid", gap: 12 }}>
              <div className="preview preview--media">
                <audio controls src={audioUrl} />
              </div>
              {result?.notice && <p className="output-notice">{result.notice}</p>}
              {result?.json !== undefined && (
                <pre className="preview preview--text" style={{ maxHeight: 200 }}>
                  {JSON.stringify(result.json, null, 2)}
                </pre>
              )}
            </div>
          ) : (
            <div className="pane__placeholder">
              <span className="empty-glyph">{playing ? <Radio size={20} /> : <Volume2 size={20} />}</span>
              <strong>{playing ? t("tool.tone.playingLive") : t("tool.tone.pressPlayOrRender")}</strong>
              <p className="muted">{t("tool.tone.hearChanges")}</p>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

(ToneGeneratorSurface as FeatureSurface).managesOptions = true;
export default ToneGeneratorSurface;
