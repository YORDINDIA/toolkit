import { useMemo, useState, type CSSProperties } from "react";
import { ArrowLeft, ArrowRight, ArrowUpRight, Search, SlidersHorizontal, Sparkles } from "lucide-react";
import type { CategoryId, InputKind, ToolSpec } from "../../core/types";
import { registry } from "../lib/bridge";
import { visibleInputKinds } from "../lib/catalogCounts";
import { useApp } from "../lib/context";
import { sortDirectory, type DirectorySort } from "../lib/categorySort";
import { toolIcon } from "../lib/categoryMeta";
import { AccentHeading, CoverArt, EmptyState, kindLabel, SectionHead, ToolRow } from "../components/Primitives";
import { cn } from "../../lib/utils";
import { asset } from "../../core/routes";

const SORTS: Array<{ id: DirectorySort; key: string }> = [
  { id: "recommended", key: "category.sort.recommended" },
  { id: "popular", key: "category.sort.popular" },
  { id: "recent", key: "category.sort.recent" },
  { id: "az", key: "category.sort.az" },
];
const KINDS: Array<InputKind | "all"> = ["all", "text", "file", "files", "folder", "none"];

export function CategoryPage({ id }: { id: CategoryId }) {
  const api = registry();
  const meta = api.CATEGORY_META.find((category) => category.id === id) ?? api.CATEGORY_META[0];
  const tools = api.toolsForCategory(id);
  const { navigate, openTool, recentTools, t } = useApp();
  const [query, setQuery] = useState("");
  const [sort, setSort] = useState<DirectorySort>("recommended");
  const [kind, setKind] = useState<InputKind | "all">("all");

  const featured = tools.filter((tool) => tool.featured).slice(0, 3);
  const popular = tools.filter((tool) => tool.popular).slice(0, 10);
  const shownKinds = visibleInputKinds(KINDS, tools);
  const visible = useMemo(() => {
    const needle = query.trim().toLowerCase();
    const filtered = tools.filter((tool) => {
      if (kind !== "all" && tool.input !== kind) return false;
      if (!needle) return true;
      return `${tool.name} ${tool.description} ${tool.keywords.join(" ")}`.toLowerCase().includes(needle);
    });
    return sortDirectory(filtered, sort, recentTools);
  }, [tools, query, kind, sort, recentTools]);

  return (
    <>
      <section className="category-hero card mt-6 p-6 md:p-8" style={{ "--cat-tint": meta?.tint } as CSSProperties}>
        <button className="link mb-6" onClick={() => navigate("/")}><ArrowLeft className="icon-flip" size={15} /> {t("category.allTools")}</button>
        <div className="flex flex-wrap items-start justify-between gap-6">
          <div className="min-w-0 max-w-[62ch]">
            <p className="micro flex items-center gap-3">{t("nav.categories")} / {String((meta?.index ?? 0) + 1).padStart(2, "0")}</p>
            <AccentHeading as="h1" className="mt-3">{t("category.toolsHeading", { label: meta?.label ?? id })}</AccentHeading>
            <p className="lede mt-3" style={{ color: "inherit", opacity: .8 }}>{meta?.description}</p>
            <div className="micro mt-5 flex flex-wrap items-center gap-2.5">
              <span className="pulse-dot" />
              {t("category.localProcessing")}
              <span>·</span>
              {t("category.toolsInFolder", { count: tools.length })}
            </div>
          </div>
          <CoverArt category={id} label={meta?.label ?? id} className="size-20 rounded-xl md:hidden [&_svg]:size-10" />
          <figure className="hidden w-[220px] shrink-0 md:block">
            <img className="aspect-[4/3] w-full rounded-xl border border-border bg-card object-cover" src={asset(`/art/category-${id}.webp`)} alt="" width={1200} height={900} loading="lazy" decoding="async" />
          </figure>
        </div>
      </section>

      {tools.length === 0 ? (
        <section className="mt-14">
          <EmptyState
            heading
            art
            icon={<Sparkles size={22} />}
            title={t("category.emptyTitle")}
            detail={t("category.emptyDetail")}
            action={<button className="btn btn--primary btn--sm" onClick={() => navigate("/images")}>{t("nav.browseAll")} <ArrowRight className="icon-flip" size={14} /></button>}
          />
        </section>
      ) : (
        <>
          <section className="mt-14">
            <SectionHead title={t("category.directoryTitle")} detail={t("category.directoryDetail", { count: tools.length })} />
            <div className="directory card overflow-hidden">
              <div className="directory__bar flex flex-col gap-3 border-b border-border p-4 lg:flex-row lg:items-center">
                <label className="filter-input flex h-10 min-w-0 flex-1 items-center gap-2.5 rounded-md border border-input bg-background px-3 shadow-sm focus-within:border-ring focus-within:ring-2 focus-within:ring-primary/30 [&_svg]:shrink-0 [&_svg]:text-muted-foreground [&_input]:w-full [&_input]:bg-transparent [&_input]:outline-none">
                  <Search size={16} />
                  <span className="sr-only">{t("category.filter")}</span>
                  <input value={query} onChange={(event) => setQuery(event.target.value)} placeholder={`${t("category.filterPlaceholder")} (${meta?.label ?? id})`} />
                </label>
                <div className="segmented flex gap-1 rounded-lg bg-muted p-1" role="group" aria-label={t("category.sortLabel")}>
                  {SORTS.map((option) => (
                    <button
                      key={option.id}
                      className={cn("min-h-8 flex-1 whitespace-nowrap rounded-md px-3 text-[13px] font-medium text-muted-foreground transition-colors hover:text-foreground lg:flex-none", sort === option.id && "bg-card font-semibold text-foreground shadow-sm")}
                      onClick={() => setSort(option.id)}
                      aria-pressed={sort === option.id}
                    >{t(option.key)}</button>
                  ))}
                </div>
              </div>
              <div className="directory__chips flex flex-wrap items-center gap-2 border-b border-border px-4 py-3">
                <span className="micro inline-flex items-center gap-1.5"><SlidersHorizontal size={12} /> {t("category.inputKind")}</span>
                {shownKinds.map((value) => (
                  <button key={value} className="chip" aria-pressed={kind === value} onClick={() => setKind(value)}>
                    {value === "all" ? t("common.all") : kindLabel(value, t)}
                    <span className="faint tnum">{value === "all" ? tools.length : tools.filter((tool) => tool.input === value).length}</span>
                  </button>
                ))}
              </div>
              <div className="directory__list">
                {visible.map((tool, index) => <ToolRow key={tool.id} tool={tool} index={index} />)}
                {visible.length === 0 && (
                  <EmptyState
                    art
                    artSrc="/art/no-match.webp"
                    icon={<Search size={22} />}
                    title={t("category.noMatches")}
                    detail={t("category.noMatchesDetail")}
                    action={<button className="btn btn--quiet btn--sm" onClick={() => { setQuery(""); setKind("all"); }}>{t("category.clearFilters")}</button>}
                  />
                )}
              </div>
            </div>
          </section>
          {featured.length > 0 && (
            <section className="mt-14">
              <SectionHead title={t("category.featuredTitle")} detail={t("category.featuredDetail")} />
              <div className="grid grid-cols-1 gap-3 md:grid-cols-3">
                {featured.map((tool, index) => <FeaturedCard key={tool.id} tool={tool} index={index} />)}
              </div>
            </section>
          )}

          {popular.length > 0 && (
            <section className="mt-14">
              <SectionHead title={t("category.popularTitle")} detail={t("category.popularDetail")} />
              <div className="flex flex-wrap gap-2">
                {popular.map((tool) => (
                  <button key={tool.id} className="popular-link inline-flex items-center gap-2 rounded-full border border-border bg-card px-4 py-2 text-sm font-medium shadow-sm transition-colors hover:bg-secondary" onClick={() => openTool(tool.id)}>
                    <span>{tool.name}</span><ArrowUpRight className="icon-flip" size={14} />
                  </button>
                ))}
              </div>
            </section>
          )}

        </>
      )}
    </>
  );
}

function FeaturedCard({ tool, index }: { tool: ToolSpec; index: number }) {
  const { openTool, t } = useApp();
  return (
    <button data-qa="card-lift" className="featured-card card card--lift group flex flex-col items-start gap-2 border-primary/30 p-5 text-start" onClick={() => openTool(tool.id)}>
      <span className="flex w-full items-center justify-between">
        <span className="micro tnum">{String(index + 1).padStart(2, "0")}</span>
        <CoverArt category={tool.category} label={tool.name} toolId={tool.id} fallbackIcon={toolIcon(tool)} className="size-9 [&_svg]:size-[18px]" />
      </span>
      <strong className="tile-title">{tool.name}</strong>
      <span className="line-clamp-2 text-sm text-muted-foreground">{tool.description}</span>
      <span className="micro mt-auto inline-flex items-center gap-1 pt-2">{t("action.open")} <ArrowUpRight className="icon-flip" size={12} /></span>
    </button>
  );
}
