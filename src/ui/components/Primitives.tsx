import { useState, type ReactNode } from "react";
import { ArrowUpRight, Check, Star, type LucideIcon } from "lucide-react";
import type { CategoryId, ToolSpec } from "../../core/types";
import { asset } from "../../core/routes";
import { useApp } from "../lib/context";
import { count } from "../lib/format";
import { registry } from "../lib/bridge";
import { categoryVisual, categoryIcon, toolIcon } from "../lib/categoryMeta";
import { cn } from "../../lib/utils";
import iconFallbacks from "../../../scripts/icon-fallbacks.json";

/** Tools with no generated icon (scripts/icon-fallbacks.json); CoverArt renders the lucide tile only. */
const ICON_FALLBACK_IDS = new Set<string>(iconFallbacks);

/** One accent word per heading. The last word is the accent. */
export function AccentHeading({ children, as: Tag = "h2", className = "" }: {
  children: string;
  as?: "h1" | "h2" | "h3";
  className?: string;
}) {
  const words = children.split(" ");
  const last = words.pop() ?? "";
  return (
    <Tag className={className}>
      {words.length > 0 && <>{words.join(" ")} </>}
      <em className="not-italic text-accent-ink">{last}</em>
    </Tag>
  );
}

export function SectionHead({ title, detail, action }: { title: string; detail?: string | null; action?: ReactNode }) {
  return (
    <div className="mb-6 flex items-end justify-between gap-5">
      <div>
        <AccentHeading as="h2">{title}</AccentHeading>
        {detail && <p className="mt-1.5 max-w-[56ch] text-sm text-muted-foreground">{detail}</p>}
      </div>
      {action}
    </div>
  );
}

export function StatusPulse({ once = false, label }: { once?: boolean; label?: string }) {
  const { t } = useApp();
  return <span className={`pulse-dot${once ? " pulse-dot--once" : ""}`} role="img" aria-label={label ?? t("status.localStatus")} />;
}

/** Watermelon-style category tile: tinted rounded square with the category icon. */
export function CoverArt({ category, label, className = "", pinned = false, toolId, fallbackIcon }: {
  category: CategoryId;
  label: string;
  className?: string;
  pinned?: boolean;
  toolId?: string;
  fallbackIcon?: LucideIcon;
}) {
  const visual = categoryVisual(category);
  const { effectiveTheme } = useApp();
  const dark = effectiveTheme === "dark";
  const tileAccent = dark ? visual.darkAccent : visual.accent;
  const [imgErrorFor, setImgErrorFor] = useState<string | null>(null);
  const showIconImg = toolId !== undefined && !ICON_FALLBACK_IDS.has(toolId) && imgErrorFor !== toolId;
  const Icon = showIconImg ? categoryIcon(category) : fallbackIcon ?? categoryIcon(category);
  return (
    <span
      className={cn("folder__face inline-grid size-12 shrink-0 place-items-center rounded-lg border", pinned && "is-pinned", toolId && "relative overflow-hidden", className)}
      style={{ background: dark ? tileAccent + "26" : visual.tint, color: tileAccent, borderColor: tileAccent + "33" }}
      aria-hidden="true"
    >
      <Icon className="size-6" />
      {showIconImg && (
        <img
          src={asset(`/icons/${toolId}.webp`)}
          loading="lazy"
          decoding="async"
          alt=""
          className="absolute inset-0 h-full w-full rounded-[inherit] object-cover"
          onError={() => setImgErrorFor(toolId ?? null)}
        />
      )}
    </span>
  );
}

export function CategoryBadge({ id, label }: { id: CategoryId; label?: string }) {
  const categories = useCategories();
  const meta = categories.find((category) => category.id === id);
  const visual = categoryVisual(id);
  const { effectiveTheme } = useApp();
  const dark = effectiveTheme === "dark";
  const tint = meta?.tint ?? visual.tint;
  const accent = dark ? visual.darkAccent : visual.accent;
  return (
    <span
      className="inline-flex shrink-0 items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-medium"
      style={{ background: dark ? accent + "26" : tint, color: accent, borderColor: accent + "33" }}
    >
      <span className="size-1.5 rounded-full" style={{ background: accent }} />
      {label ?? meta?.label ?? id}
    </span>
  );
}

function useCategories() { return registry().CATEGORY_META; }

export function kindLabel(kind: ToolSpec["input"], t: (key: string) => string): string {
  switch (kind) {
    case "text": return t("kind.text");
    case "file": return t("kind.file");
    case "files": return t("kind.files");
    case "folder": return t("kind.folder");
    case "camera": return t("kind.camera");
    case "microphone": return t("kind.mic");
    case "screen": return t("kind.screen");
    case "none": return t("kind.none");
  }
}

export function ToolRow({ tool, index, showStar = true, showCategory = false, pinned = false }: {
  tool: ToolSpec;
  index?: number;
  showStar?: boolean;
  showCategory?: boolean;
  pinned?: boolean;
}) {
  const { favorites, toggleFavorite, openTool, t } = useApp();
  const favorite = favorites.includes(tool.id);
  const categories = useCategories();
  const category = categories.find((item) => item.id === tool.category);
  const visual = categoryVisual(tool.category);
  return (
    <div className={cn("tool-row st-li group flex items-center gap-3 border-b border-border px-4 py-3 last:border-b-0 hover:bg-secondary/60", pinned && "is-pinned")}>
      {index !== undefined && <span className="tnum w-7 shrink-0 font-mono text-xs text-muted-foreground">{String(index + 1).padStart(2, "0")}</span>}
      <CoverArt category={tool.category} label={tool.name} toolId={tool.id} fallbackIcon={toolIcon(tool)} pinned={pinned} className="size-10 [&_svg]:size-5" />
      <button className="tool-row__main min-w-0 flex-1 text-start" onClick={() => openTool(tool.id)}>
        <span className="tool-row__title flex flex-wrap items-center gap-2 text-[15px] font-medium tracking-[-0.01em]">
          {tool.name}
          {tool.featured && <span className="rounded-full bg-primary px-2 py-0.5 text-[11px] font-semibold text-primary-foreground">{t("tag.featured")}</span>}
          {tool.popular && <span className="rounded-full border border-border bg-secondary px-2 py-0.5 text-[11px] font-medium text-secondary-foreground">{t("tag.popular")}</span>}
        </span>
        <span className="mt-0.5 block truncate text-[13px] text-muted-foreground">{tool.description}</span>
      </button>
      {showCategory && (
        <span className="inline-flex shrink-0 items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-medium" style={{ background: category?.tint ?? visual.tint, color: visual.accent, borderColor: visual.accent + "33" }}>
          {category?.label ?? tool.category}
        </span>
      )}
      <span className="micro hidden shrink-0 sm:inline">{kindLabel(tool.input, t)}</span>
      {showStar && (
        <button
          className={cn("icon-btn size-9 shrink-0", favorite && "border-primary bg-primary/15 text-accent-ink")}
          onClick={() => toggleFavorite(tool.id)}
          aria-label={t(favorite ? "row.removeFavorite" : "row.addFavorite", { name: tool.name })}
          aria-pressed={favorite}
        >
          {favorite ? <Check size={15} /> : <Star size={15} />}
        </button>
      )}
      <button className="icon-btn row-open size-9 shrink-0" onClick={() => openTool(tool.id)} aria-label={t("row.openNamed", { name: tool.name })}>
        <ArrowUpRight className="icon-flip" size={17} />
      </button>
    </div>
  );
}

export function EmptyState({ icon, title, detail, action, art, artSrc = "/art/empty.webp", heading }: {
  icon: ReactNode;
  title: string;
  detail: string;
  action?: ReactNode;
  art?: boolean;
  artSrc?: string;
  heading?: boolean;
}) {
  return (
    <div className="empty-state card flex flex-col items-center gap-2.5 px-6 py-10 text-center">
      {art && <img className="mb-2 aspect-[4/3] w-full max-w-[220px] rounded-lg object-cover" src={asset(artSrc)} alt="" width={1152} height={864} loading="lazy" decoding="async" />}
      <span className="grid size-11 place-items-center rounded-lg bg-primary/15 text-accent-ink">{icon}</span>
      <strong role={heading ? "heading" : undefined} aria-level={heading ? 2 : undefined} className="text-[15px] font-semibold">{title}</strong>
      <p className="max-w-[42ch] text-[13px] text-muted-foreground">{detail}</p>
      {action}
    </div>
  );
}

export function StatStrip({ items }: { items: Array<{ value: string; label: string }> }) {
  return (
    <div className="grid grid-cols-3 overflow-hidden rounded-xl border border-border bg-card shadow-sm">
      {items.map((item, index) => (
        <div className={cn("flex flex-col items-center gap-1 px-4 py-5 text-center", index > 0 && "border-s border-border")} key={item.label}>
          <strong className="tnum text-2xl font-semibold tracking-tight">{item.value}</strong>
          <span className="micro">{item.label}</span>
        </div>
      ))}
    </div>
  );
}

export function CategoryCount({ value }: { value: number }) {
  return <span className="tnum">{count(value)}</span>;
}
