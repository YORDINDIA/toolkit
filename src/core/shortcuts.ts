// Global keyboard shortcuts. Bare keys never fire while the user is typing.

export type PhotoToolKey = "v" | "c" | "t" | "r" | "o" | "a" | "b" | "e";

export interface GlobalShortcutHandlers {
  onSearch?: () => void;
  onOpen?: () => void;
  onPaste?: () => void;
  onShortcuts?: () => void;
  onHome?: () => void;
  onEscape?: () => void;
  onClose?: () => void;
  onFocusSearch?: () => void;
  onSlash?: () => void;
  onToggleTheme?: () => void;
  onRun?: () => void;
  onCancel?: () => void;
  onUndo?: () => void;
  onRedo?: () => void;
  onSave?: () => void;
  onExport?: () => void;
  onZoomReset?: () => void;
  onZoomFit?: () => void;
  onZoomIn?: () => void;
  onZoomOut?: () => void;
  onPan?: (active: boolean) => void;
  onDelete?: () => void;
  onPhotoTool?: (key: PhotoToolKey) => void;
  /** Gate editor-only keys (photo tools, pan, delete) to a tool workspace. */
  editorActive?: () => boolean;
  /** Return false to suspend all shortcuts, e.g. while a modal owns input. */
  enabled?: () => boolean;
}

const PHOTO_TOOLS = new Set<PhotoToolKey>(["v", "c", "t", "r", "o", "a", "b", "e"]);

function isTypingTarget(target: EventTarget | null): boolean {
  const element = target as HTMLElement | null;
  if (!element) return false;
  const tag = element.tagName?.toLowerCase();
  if (tag === "input" || tag === "textarea" || tag === "select") return true;
  if (element.isContentEditable) return true;
  if (typeof element.closest === "function" &&
      element.closest('[contenteditable="true"],[role="textbox"],[data-typing]')) return true;
  return false;
}

function invoke(handler: (() => void) | undefined, event: KeyboardEvent): boolean {
  if (!handler) return false;
  event.preventDefault();
  handler();
  return true;
}

/** Install listeners and return a cleanup function. */
export function installGlobalShortcuts(handlers: GlobalShortcutHandlers): () => void {
  let spaceDown = false;

  const releasePan = () => {
    if (!spaceDown) return;
    spaceDown = false;
    handlers.onPan?.(false);
  };

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.defaultPrevented || event.isComposing || event.key === "Process") return;
    if (handlers.enabled?.() === false) return;
    const mod = event.metaKey || event.ctrlKey;
    const typing = isTypingTarget(event.target);
    const key = event.key.toLowerCase();

    // Match OneMacApp's launcher chord when the page has focus.
    if (event.ctrlKey && event.altKey && event.code === "Space") {
      return invoke(handlers.onSearch ?? handlers.onFocusSearch, event);
    }

    if (mod) {
      // mod+V must not steal a native paste inside a text field.
      if (key === "v" && !typing) return invoke(handlers.onPaste, event);
      if (key === "k") return invoke(handlers.onSearch ?? handlers.onFocusSearch, event);
      if (key === "o") return invoke(handlers.onOpen, event);
      if (event.key === "Enter") return invoke(handlers.onRun, event);
      if (key === "z") return invoke(event.shiftKey ? handlers.onRedo : handlers.onUndo, event);
      if (key === "s") return invoke(handlers.onSave, event);
      if (key === "e") return invoke(handlers.onExport, event);
      if (key === "0") return invoke(handlers.onZoomReset, event);
      if (key === "1") return invoke(handlers.onZoomFit ?? handlers.onZoomReset, event);
      if (key === "+" || key === "=" || event.code === "NumpadAdd") return invoke(handlers.onZoomIn, event);
      if (key === "-" || event.code === "NumpadSubtract") return invoke(handlers.onZoomOut, event);
      if (event.shiftKey && key === "l") return invoke(handlers.onToggleTheme, event);
      if (event.shiftKey && key === "h") return invoke(handlers.onHome, event);
      return;
    }

    if (event.key === "Escape") {
      invoke(handlers.onEscape ?? handlers.onClose ?? handlers.onCancel, event);
      releasePan();
      return;
    }

    // Alt/Control alone are not shortcuts.
    if (event.altKey || typing) return;

    if (event.shiftKey && (event.key === "?" || key === "?")) {
      return invoke(handlers.onShortcuts, event);
    }
    if (event.key === "/" || key === "/") {
      return invoke(handlers.onSlash ?? handlers.onFocusSearch, event);
    }

    const editor = handlers.editorActive?.() ??
      Boolean(handlers.onPhotoTool || handlers.onPan || handlers.onDelete);
    if (!editor) return;

    if (event.key === " " || event.code === "Space") {
      if (!spaceDown) {
        spaceDown = true;
        handlers.onPan?.(true);
      }
      event.preventDefault();
      return;
    }
    if (event.key === "Delete" || event.key === "Backspace") {
      return invoke(handlers.onDelete, event);
    }
    if (event.shiftKey) return;
    if (PHOTO_TOOLS.has(key as PhotoToolKey)) {
      event.preventDefault();
      handlers.onPhotoTool?.(key as PhotoToolKey);
    }
  };

  const onKeyUp = (event: KeyboardEvent) => {
    if (event.key === " " || event.code === "Space") releasePan();
  };

  window.addEventListener("keydown", onKeyDown);
  window.addEventListener("keyup", onKeyUp);
  window.addEventListener("blur", releasePan);

  return () => {
    window.removeEventListener("keydown", onKeyDown);
    window.removeEventListener("keyup", onKeyUp);
    window.removeEventListener("blur", releasePan);
    releasePan();
  };
}
