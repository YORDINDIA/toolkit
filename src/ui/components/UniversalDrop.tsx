import { useCallback, useEffect, useRef, useState } from "react";
import { ArrowUpRight, ClipboardPaste, FileUp, FolderUp, Upload } from "lucide-react";
import { asset } from "../../core/routes";
import { useApp } from "../lib/context";
import { storage } from "../lib/bridge";
import { toolIcon } from "../lib/categoryMeta";
import { bytes } from "../lib/format";
import { detectFiles, recommendTools } from "../lib/recommend";

export type ClipboardRead =
  | { kind: "files"; files: File[] }
  | { kind: "text"; text: string }
  | { kind: "empty" }
  | { kind: "blocked" };

/** Read the clipboard. Try files and text first, then text only. A denied read returns "blocked". */
export async function readClipboard(): Promise<ClipboardRead> {
  if (typeof navigator === "undefined" || !navigator.clipboard) return { kind: "blocked" };
  try {
    const items = await navigator.clipboard.read();
    const files: File[] = [];
    let text = "";
    for (const item of items) {
      for (const type of item.types) {
        if (type === "text/plain") {
          if (!text) text = await (await item.getType(type)).text();
        } else if (!type.startsWith("text/")) {
          const blob = await item.getType(type);
          const extension = type.split("/")[1]?.split("+")[0] || "bin";
          files.push(new File([blob], `clipboard-${files.length + 1}.${extension}`, { type }));
        }
      }
    }
    if (files.length) return { kind: "files", files };
    if (text) return { kind: "text", text };
    return { kind: "empty" };
  } catch {
    // read() needs permission and is missing in some browsers. Try text only.
  }
  try {
    const text = await navigator.clipboard.readText();
    return text ? { kind: "text", text } : { kind: "empty" };
  } catch {
    return { kind: "blocked" };
  }
}

export function UniversalDrop() {
  const { setHandoff, openTool, t, navigate, refreshRecentFiles, handoff: sharedHandoff } = useApp();
  const [files, setFiles] = useState<File[]>([]);
  const [text, setText] = useState("");
  const [notice, setNotice] = useState("");
  const [hot, setHot] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);
  const folderRef = useRef<HTMLInputElement>(null);

  const acceptFiles = useCallback(async (incoming: File[], source: "drop" | "picker") => {
    if (!incoming.length) return;
    setNotice("");
    setFiles(incoming);
    setText("");
    const first = incoming[0];
    const textLike = /\.(txt|md|csv|tsv|json|jsonl|ya?ml|js|jsx|ts|tsx|py|css|html|xml|log)$/i.test(first.name) || first.type.startsWith("text/");
    let content = "";
    if (textLike && incoming.length === 1) {
      try { content = await first.text(); } catch { content = ""; }
    }
    setHandoff({ files: incoming, text: content || undefined, source, at: Date.now() });
    void storage.addRecentFile(incoming.slice(0, 8), "home").then(() => { void refreshRecentFiles(); });
  }, [setHandoff, refreshRecentFiles]);

  const paste = useCallback(async () => {
    const result = await readClipboard();
    if (result.kind === "files") {
      await acceptFiles(result.files, "drop");
      return;
    }
    if (result.kind === "text") {
      setNotice("");
      setText(result.text);
      setFiles([]);
      setHandoff({ text: result.text, source: "paste", at: Date.now() });
      return;
    }
    setNotice(t(result.kind === "blocked" ? "drop.clipboardBlocked" : "drop.clipboardEmpty"));
  }, [acceptFiles, setHandoff, t]);

  // Cmd+V and lk:paste store the clipboard result as the shared handoff. Show a paste in this card.
  // Start empty, so a handoff set before this card mounts (during app boot) still shows.
  const seenHandoff = useRef<typeof sharedHandoff>(null);
  useEffect(() => {
    if (!sharedHandoff || sharedHandoff === seenHandoff.current) return;
    seenHandoff.current = sharedHandoff;
    if (sharedHandoff.source !== "paste") return;
    setNotice("");
    setFiles(sharedHandoff.files ?? []);
    setText(sharedHandoff.text ?? "");
  }, [sharedHandoff]);

  useEffect(() => {
    const onPaste = (event: ClipboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (target && (target.isContentEditable || ["INPUT", "TEXTAREA"].includes(target.tagName))) return;
      const incoming = Array.from(event.clipboardData?.files ?? []);
      if (incoming.length) {
        event.preventDefault();
        void acceptFiles(incoming, "drop");
        return;
      }
      const pasted = event.clipboardData?.getData("text/plain");
      if (!pasted) return;
      setNotice("");
      setText(pasted);
      setFiles([]);
      setHandoff({ text: pasted, source: "paste", at: Date.now() });
    };
    window.addEventListener("paste", onPaste);
    return () => {
      window.removeEventListener("paste", onPaste);
    };
  }, [setHandoff, acceptFiles]);

  const detected = detectFiles(files);
  const handoff = files.length ? { files, source: "drop" as const, at: Date.now() } : text ? { text, source: "paste" as const, at: Date.now() } : null;
  const recommended = recommendTools(handoff);
  const hasInput = files.length > 0 || Boolean(text);

  return (
    <div className={`universal-drop card${hot ? " is-hot" : ""}`}>
      <div className="universal-drop__main">
        <div
          data-qa="universal-drop" className={`drop-target${hot ? " is-hot" : ""}`}
          onDragEnter={(event) => { event.preventDefault(); setHot(true); }}
          onDragOver={(event) => { event.preventDefault(); setHot(true); }}
          onDragLeave={(event) => { event.preventDefault(); if (!event.currentTarget.contains(event.relatedTarget as Node)) setHot(false); }}
          onDrop={(event) => { event.preventDefault(); event.stopPropagation(); setHot(false); void acceptFiles(Array.from(event.dataTransfer.files), "drop"); }}
        >
          <input ref={fileRef} type="file" multiple className="sr-only" aria-label={t("action.upload")} onClick={(event) => { event.currentTarget.value = ""; }} onChange={(event) => void acceptFiles(Array.from(event.target.files ?? []), "picker")} />
          <input ref={folderRef} type="file" multiple className="sr-only" aria-label={t("drop.chooseFolder")} {...{ webkitdirectory: "" }} onClick={(event) => { event.currentTarget.value = ""; }} onChange={(event) => void acceptFiles(Array.from(event.target.files ?? []), "picker")} />
          <div className="drop-target__head">
            <span className="drop-target__icon"><Upload size={22} /></span>
            {!hasInput && (
              <img className="drop-target__spot" src={asset("/art/spot-drop.webp")} alt="" width={1152} height={864} loading="lazy" decoding="async" />
            )}
          </div>
          <strong>
            {files.length
              ? (files.length === 1 ? t("drop.readyFile") : t("drop.readyFiles", { count: files.length }))
              : text ? t("drop.readyText") : t("action.dropFiles")}
          </strong>
          <span className="muted">
            {files.length
              ? `${bytes(files.reduce((total, file) => total + file.size, 0))} · ${t("drop.nothingUploaded")}`
              : text ? t("drop.charsFromClipboard", { count: text.length }) : t("drop.pasteHint")}
          </span>
          <div className="drop-target__actions">
            <button className="btn btn--primary btn--sm" onClick={() => fileRef.current?.click()}><FileUp size={15} /> {t("action.upload")}</button>
            <button className="btn btn--quiet btn--sm" onClick={() => folderRef.current?.click()}><FolderUp size={15} /> {t("drop.chooseFolder")}</button>
            <button className="btn btn--quiet btn--sm" onClick={() => void paste()}><ClipboardPaste size={15} /> {t("action.paste")}</button>
          </div>
          {notice && <p className="drop-notice" role="status">{notice}</p>}
        </div>
        <div className="universal-drop__side">
          <p className="micro">{t("drop.detectedInput")}</p>
          {detected.length || text ? (
            <ul className="detected-list">
              {detected.map((kind) => (
                <li key={`${kind.label}-${kind.format}`}>
                  <span className="detected-list__dot" />
                  <strong>{kind.label}</strong>
                  <span className="muted">{kind.format}</span>
                  <em className="tnum">{kind.count}</em>
                </li>
              ))}
              {text && <li><span className="detected-list__dot" /><strong>{t("kind.text")}</strong><span className="muted">{t("drop.clipboardSource")}</span><em className="tnum">1</em></li>}
            </ul>
          ) : (
            <p className="muted universal-drop__hint">{t("drop.hint")}</p>
          )}
          <p className="micro">{t("drop.recommendedTools")}</p>
          <div className="recommend-list">
            {recommended.map((tool) => {
              const Icon = toolIcon(tool);
              return (
                <button key={tool.id} className="recommend-list__item" onClick={() => { if (handoff) setHandoff({ ...handoff, source: "recommend" }); openTool(tool.id); }}>
                  <Icon size={14} />
                  <span>{tool.name}</span>
                  <ArrowUpRight className="icon-flip" size={14} />
                </button>
              );
            })}
          </div>
          {hasInput && (
            <button className="link btn btn--sm" onClick={() => navigate("/recent")}>{t("drop.seeRecentFiles")} <ArrowUpRight className="icon-flip" size={13} /></button>
          )}
        </div>
      </div>
    </div>
  );
}
