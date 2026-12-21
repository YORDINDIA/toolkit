import { createRoot } from "react-dom/client";
import "@fontsource-variable/inter";
import "@fontsource-variable/jetbrains-mono";
import "../../../src/styles/index.css";
import "./runtime.css";
import { TOOLS } from "../../../src/core/registry";
import { loadImplementation, runTool } from "../../../src/core/runner";
import { SURFACE_LOADERS } from "../../../src/core/surface-manifest.generated";
import { DEFAULT_PREFERENCES, type ToolSpec, type ToolResult } from "../../../src/core/types";
import { parsePath } from "../../../src/core/routes";
import { AppContext, type AppContextValue } from "../../../src/ui/lib/context";
import { loadToolSurface, getRegisteredSurface, t } from "../../../src/ui/lib/bridge";
import { defaults, Preview, ToolWorkspace } from "../../../src/ui/pages/ToolWorkspace";
import { buildExportOptions, copyableText, materialize, probeEncodeSupport } from "../../../src/ui/components/exportOptions";

const root = createRoot(document.getElementById("root")!);
const tools = new Map(TOOLS.map(tool => [tool.id, tool]));
const codecs = probeEncodeSupport();
let channel: MessagePort;
let spec: ToolSpec;
let dark = false;
let active: AbortController | undefined;
let exportsList: ReturnType<typeof buildExportOptions> = [];
let download: Blob | undefined;

function send(type: string, data: Record<string, unknown> = {}) {
  channel.postMessage(JSON.stringify({ type, ...data }));
}
function fail(error: unknown) {
  send("error", { message: error instanceof Error ? error.message : String(error) });
}
function render(content: React.ReactNode) {
  const ignore = () => {};
  const context: AppContextValue = {
    locale: "en", effectiveTheme: dark ? "dark" : "light",
    prefs: { ...DEFAULT_PREFERENCES, rememberFiles: false }, favorites: [], recentTools: [], recentFiles: [],
    location: parsePath("/tools/" + spec.id + "/"), handoff: null, paletteOpen: false, shortcutsOpen: false,
    openTool: id => send("navigate", { id }), navigate: ignore, openCategory: ignore, setHandoff: ignore,
    setPrefs: ignore, toggleFavorite: ignore, toggleTheme: ignore, setPaletteOpen: ignore, setShortcutsOpen: ignore,
    refreshRecentFiles: async () => {}, refreshLocalState: async () => {}, t: (key, vars) => t(key, "en", vars),
  };
  root.render(<AppContext.Provider value={context}>{content}</AppContext.Provider>);
}

async function open(id: string, editor: boolean) {
  const selected = tools.get(id);
  if (!selected) throw new Error("Tool not found");
  spec = selected;
  const custom = Object.hasOwn(SURFACE_LOADERS, spec.impl);
  await loadImplementation(spec.impl);
  if (custom) {
    await SURFACE_LOADERS[spec.impl]();
    await loadToolSurface(spec.impl);
    if (!getRegisteredSurface(spec.impl)) throw new Error("Could not start the editor. Update Android System WebView and try again.");
  }
  render(custom || editor ? <ToolWorkspace recordFiles={false} key={id} spec={spec} /> : null);
  send("ready", { id, editor: custom || editor });
}

function offer(name: string, blob: Blob) {
  if (download) throw new Error("Finish saving the previous file first.");
  download = blob;
  send("save", { name, mime: blob.type || "application/octet-stream", size: blob.size });
}
// The website's editors create short-lived blob URLs. Hold the blob until
// Android's document picker completes, then transfer one bounded chunk at a time.
const click = HTMLAnchorElement.prototype.click;
HTMLAnchorElement.prototype.click = function () {
  if (!this.hasAttribute("download")) return click.call(this);
  void saveLink(this).catch(fail);
};
async function saveLink(link: HTMLAnchorElement) {
  if (!/^(blob:|data:)/.test(link.href)) throw new Error("Only local downloads can be saved.");
  const blob = await (await fetch(link.href)).blob();
  offer(link.download || "result", blob);
}
document.addEventListener("click", event => {
  const link = (event.target as Element)?.closest<HTMLAnchorElement>("a[download]");
  if (link) { event.preventDefault(); void saveLink(link).catch(fail); }
}, true);

type Source = { name: string; path: string; mime: string; relative?: string };
async function inputFile(source: Source, signal: AbortSignal) {
  const response = await fetch(source.path, { signal });
  if (!response.ok) throw new Error("Could not open " + source.name);
  const file = new File([await response.blob()], source.name, { type: source.mime });
  if (source.relative) Object.defineProperty(file, "webkitRelativePath", { value: source.relative });
  return file;
}
// WebView file chooser parameters lose the webkitdirectory flag.
let directoryInput: HTMLInputElement | undefined;
let directoryButton: HTMLButtonElement | null = null;
document.addEventListener("click", event => {
  const input = event.target;
  if (!(input instanceof HTMLInputElement) || input.type !== "file" || !input.hasAttribute("webkitdirectory")) return;
  event.preventDefault();
  if (!directoryInput) {
    directoryInput = input;
    directoryButton = document.querySelector<HTMLButtonElement>("button[data-folder-picker]");
    if (directoryButton) directoryButton.disabled = true;
    send("directory");
  }
}, true);

async function deliverDirectory(files: Source[]) {
  const input = directoryInput;
  try {
    if (!input?.isConnected || !files.length) return;
    const transfer = new DataTransfer();
    const signal = new AbortController().signal;
    for (const file of files) transfer.items.add(await inputFile(file, signal));
    input.files = transfer.files;
    input.dispatchEvent(new Event("change", { bubbles: true }));
  } finally {
    directoryInput = undefined;
    if (directoryButton) directoryButton.disabled = false;
    directoryButton = null;
  }
}
function reset() {
  active?.abort();
  active = undefined;
  exportsList = [];
  render(null);
}
async function run(text: string, sources: Source[], options: Record<string, unknown>) {
  reset();
  const controller = new AbortController();
  active = controller;
  const signal = controller.signal;
  try {
    const files: File[] = [];
    for (const source of sources) files.push(await inputFile(source, signal));
    const result: ToolResult = await runTool(spec, {
      text: text || undefined, files: files.length ? files : undefined,
      options: { ...defaults(spec), ...options }, locale: "en",
    }, { signal, onProgress: value => { if (!signal.aborted) send("progress", { value: value <= 1 ? value : value / 100 }); } });
    const url = result.preview?.data;
    if (typeof url === "string" && url.startsWith("blob:")) {
      const release = () => URL.revokeObjectURL(url);
      if (signal.aborted) release();
      else signal.addEventListener("abort", release, { once: true });
    }
    const support = await codecs;
    if (signal.aborted) return;
    exportsList = buildExportOptions(spec, result, support);
    const preview = !["text", "code", "none"].includes(result.preview?.kind ?? spec.preview);
    if (preview) render(<Preview spec={spec} result={result} />);
    const output = copyableText(result);
    send("result", {
      preview, text: output.slice(0, 32768), truncated: output.length > 32768,
      metadata: result.metadata, notice: result.notice,
      exports: exportsList.map(({ label, detail }) => ({ label, detail })),
    });
  } catch (error) { if (!signal.aborted) fail(error); }
}
type Command = { type: string; id: string; editor?: boolean; dark?: boolean; text?: string; files?: Source[];
  options?: Record<string, unknown>; index: number; offset: number };
async function receive(msg: Command) {
  switch (msg.type) {
    case "open":
      dark = !!msg.dark;
      document.documentElement.classList.toggle("dark", dark);
      document.documentElement.dataset.theme = dark ? "dark" : "light";
      return open(msg.id, !!msg.editor);
    case "directory": return deliverDirectory(msg.files ?? []);
    case "run": return run(msg.text ?? "", msg.files ?? [], msg.options ?? {});
    case "reset": return reset();
    case "export": {
      const { name, blob } = await materialize(exportsList[msg.index].source);
      return offer(name, blob);
    }
    case "finish": download = undefined; break;
    case "read": {
      if (!download) throw new Error("Download expired");
      const chunk = await download.slice(msg.offset, msg.offset + 49152).arrayBuffer();
      const data = btoa(String.fromCharCode(...new Uint8Array(chunk)));
      send("chunk", { data, offset: msg.offset });
      break;
    }
  }
}
window.addEventListener("message", event => {
  if (channel || event.data !== "toolkit" || !event.ports[0] || event.source && event.source !== window) return;
  channel = event.ports[0];
  channel.onmessage = event => { void receive(JSON.parse(event.data)).catch(fail); };
  send("connected");
});
