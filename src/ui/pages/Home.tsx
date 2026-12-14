import { useState } from "react";
import { ArrowRight, ArrowUpRight, BookOpen, Coffee, Heart, Image as ImageIcon, LockKeyhole, ShieldCheck, Star } from "lucide-react";
import type { CategoryId, ToolSpec } from "../../core/types";
import { registry } from "../lib/bridge";
import { folderToolCount, publicToolCount, visibleCategories } from "../lib/catalogCounts";
import { toolIcon } from "../lib/categoryMeta";
import { useApp } from "../lib/context";
import { bytes, fileExtension, timeAgo } from "../lib/format";
import { AccentHeading, CategoryBadge, CoverArt, SectionHead, ToolRow } from "../components/Primitives";
import { UniversalDrop } from "../components/UniversalDrop";
import { cn } from "../../lib/utils";
import { asset } from "../../core/routes";

const sectionClass = "mt-10 md:mt-12";

export function Home() {
  const api = registry();
  // Categories with no tools (Career) are hidden until they have tools.
  const categories = visibleCategories(api.CATEGORY_META);
  const toolCount = publicToolCount(api.TOOLS);
  const { t, navigate, favorites, recentFiles, locale, openTool, toggleFavorite } = useApp();
  const resolve = (id: string) => api.findTool(id) ?? api.TOOLS.find((tool) => tool.id === id);
  const quick = (api.FEATURED_IDS.length ? api.FEATURED_IDS : ["image-compress", "json-studio", "regex-tester", "pdf-merge", "word-counter", "qr-generator", "color-tools", "unit-converter"])
    .map(resolve).filter(Boolean) as ToolSpec[];
  const quickTools = [...quick, ...api.TOOLS.filter((tool) => tool.quick && !quick.includes(tool))].slice(0, 12);
  const mostUsed = (api.MOST_USED_IDS.length >= 16 ? api.MOST_USED_IDS : [
    ...api.MOST_USED_IDS,
    "pdf-to-text", "image-to-pdf", "case-converter", "url-encoder",
  ]).map(resolve).filter(Boolean) as ToolSpec[];
  const favoriteTools = favorites.map(resolve).filter(Boolean) as ToolSpec[];
  // Keep the suggestion buttons in place while users save tools. On their
  // next visit, show their saved list before the quick actions.
  const [showSavedFirst] = useState(() => favoriteTools.length > 0);
  const yourTools = (
    <section className={sectionClass}>
      <SectionHead
        title={t("home.yourTools")}
        detail={t("home.favoritesDetail")}
        action={<button className="link" onClick={() => navigate("/favorites")}>{t("home.allFavorites")} <ArrowUpRight className="icon-flip" size={13} /></button>}
      />
      {showSavedFirst && favoriteTools.length ? (
        <div className="your-tools card overflow-hidden">
          {favoriteTools.slice(0, 5).map((tool) => <ToolRow key={tool.id} tool={tool} showCategory pinned />)}
        </div>
      ) : (
        <div className="your-tools your-tools--empty card flex flex-col items-start gap-3 p-6">
          <div className="grid size-11 place-items-center rounded-lg bg-primary/15 text-accent-ink [&_svg]:size-[22px]"><Heart size={22} /></div>
          <div><strong className="tile-title">{t("home.starTitle")}</strong><p className="mt-1 text-sm text-muted-foreground">{t("home.starBody")}</p></div>
          <div className="flex flex-wrap gap-2">
            {quickTools.slice(0, 3).map((tool) => (
              <button key={tool.id} className="chip" aria-pressed={favorites.includes(tool.id)} onClick={() => toggleFavorite(tool.id)}>
                <Star size={13} fill={favorites.includes(tool.id) ? "currentColor" : "none"} /> {tool.name}
              </button>
            ))}
          </div>
        </div>
      )}
    </section>
  );

  return (
    <>
      <section className="hero pt-4 md:pt-7">
        <div className="mb-5 flex items-center justify-between gap-6 md:mb-6">
          <div className="min-w-0 max-w-3xl">
            <AccentHeading as="h1" className="text-balance">{t("home.title")}</AccentHeading>
            <p className="lede mt-3">{t("home.lede")}</p>
            <div className="hero__actions mt-4 flex flex-wrap gap-2">
              <a className="btn btn--primary" href="#browse">
                {t("home.browseTools", { count: toolCount })} <ArrowRight className="icon-flip" size={16} />
              </a>
              {favoriteTools.length > 0 && (
                <button className="btn btn--quiet" onClick={() => navigate("/favorites")}>
                  <Heart size={15} /> {t("nav.favorites")}
                </button>
              )}
            </div>
          </div>
          <figure className="hidden w-56 shrink-0 lg:block xl:w-72">
            <img className="aspect-[3/2] w-full rounded-xl border border-border bg-card object-cover" src={asset("/art/home-hero.webp")} alt="" width={1200} height={800} decoding="async" />
          </figure>
        </div>
        <UniversalDrop />
      </section>

      {showSavedFirst && yourTools}

      <section className="mt-7 md:mt-9">
        <AccentHeading className="mb-4">{t("home.quick")}</AccentHeading>
        <div className="quick-grid grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3">
          {quickTools.map((tool) => (
            <button
              key={tool.id}
              data-qa="card-lift"
              className="quick-card card card--lift group flex items-center gap-3 p-4 text-start transition-shadow hover:shadow-md"
              onClick={() => openTool(tool.id)}
            >
              <CoverArt category={tool.category} label={tool.name} toolId={tool.id} fallbackIcon={toolIcon(tool)} className="size-11 shrink-0" />
              <span className="min-w-0 flex-1">
                <strong className="block font-semibold tracking-tight">{tool.name}</strong>
                <span className="mt-0.5 line-clamp-2 text-sm text-muted-foreground">{tool.description}</span>
              </span>
              <ArrowRight className="icon-flip shrink-0 text-muted-foreground group-hover:text-accent-ink" size={16} />
            </button>
          ))}
        </div>
      </section>

      <section className={sectionClass}>
        <SectionHead title={t("home.recent")} detail={t("home.recentFilesDetail")} />
        {recentFiles.length ? (
          <div className="recent-files card overflow-hidden">
            {recentFiles.slice(0, 6).map((record) => (
              <div className="flex items-center gap-3 border-b border-border px-4 py-3 last:border-b-0" key={record.id}>
                <span className="grid size-10 shrink-0 place-items-center overflow-hidden rounded-md bg-muted text-muted-foreground [&_img]:size-full [&_img]:object-cover">
                  {record.thumb ? <img src={record.thumb} alt="" /> : <ImageIcon size={18} />}
                </span>
                <span className="min-w-0 flex-1">
                  <strong className="block truncate text-sm font-medium">{record.name}</strong>
                  <span className="micro">{fileExtension(record.name)} · {bytes(record.size)} · {timeAgo(record.openedAt, locale)}</span>
                </span>
                <CategoryBadge id={(registry().findTool(record.toolId)?.category ?? "images") as CategoryId} />
              </div>
            ))}
          </div>
        ) : (
          <div className="recent-files recent-files--empty card flex flex-wrap items-center gap-4 p-5">
            <span className="grid size-11 place-items-center rounded-lg bg-primary/15 text-accent-ink"><BookOpen size={20} /></span>
            <div className="min-w-0 flex-1"><strong className="text-[15px] font-semibold">{t("home.noRecentTitle")}</strong><p className="text-sm text-muted-foreground">{t("home.noRecentBody")}</p></div>
            <button className="btn btn--quiet btn--sm" onClick={() => navigate("/recent")}>{t("home.seeRecentTools")}</button>
          </div>
        )}
      </section>

      {!showSavedFirst && yourTools}

      <section className={sectionClass}>
        <SectionHead
          title={t("home.mostUsed")}
          detail={t("home.mostUsedDetail")}
          action={<button className="link" onClick={() => navigate("/recent")}>{t("nav.recent")} <ArrowUpRight className="icon-flip" size={13} /></button>}
        />
        <div className="most-used grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-4">
          {mostUsed.slice(0, 16).map((tool, index) => (
            <button key={tool.id} data-qa="card-lift" className="card--lift group flex items-center gap-3 rounded-lg border border-border bg-card px-4 py-3.5 text-start shadow-sm transition-colors hover:bg-secondary/70" onClick={() => openTool(tool.id)}>
              <span className="micro tnum">{String(index + 1).padStart(2, "0")}</span>
              <span className="min-w-0 flex-1">
                <strong className="block truncate text-sm font-medium">{tool.name}</strong>
                <span className="block truncate text-xs text-muted-foreground">{registry().CATEGORY_META.find((category) => category.id === tool.category)?.label ?? tool.category}</span>
              </span>
              <ArrowUpRight className="icon-flip shrink-0 text-muted-foreground group-hover:text-accent-ink" size={15} />
            </button>
          ))}
        </div>
      </section>

      <section className={cn(sectionClass, "scroll-mt-20")} id="browse">
        <SectionHead
          title={t("home.browse")}
          detail={t("home.browseDetail", { count: categories.length })}
        />
        <p className="muted micro">{t("home.foldersNote")}</p>
        <div className="folder-grid mt-4 grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {categories.map((category, position) => (
            <button key={category.id} className="folder-card card card--lift group flex gap-4 p-5 text-start" onClick={() => navigate(`/${category.id}`)}>
              <CoverArt category={category.id} label={category.label} />
              <span className="flex min-w-0 flex-1 flex-col gap-1.5">
                <span className="micro tnum">{String(position + 1).padStart(2, "0")} / {categories.length}</span>
                <strong className="tile-title">{category.label}</strong>
                <span className="line-clamp-2 text-sm text-muted-foreground">{category.description}</span>
                <span className="folder-card__foot micro mt-auto inline-flex items-center gap-1.5 pt-2"><span className="tnum">{folderToolCount(api.toolsForCategory, category.id)}</span> {t("common.tools").toLowerCase()} <ArrowRight className="icon-flip" size={13} /></span>
              </span>
            </button>
          ))}
        </div>
      </section>

      <section className={cn(sectionClass, "overflow-hidden rounded-xl bg-foreground p-6 text-background md:p-10 dark:bg-card dark:text-foreground dark:border dark:border-border")}>
        <div className="micro flex items-center gap-2 text-background/70 dark:text-muted-foreground"><LockKeyhole size={13} /> {t("home.privacyBand")}</div>
        <AccentHeading as="h2" className="mt-3">{t("pages.privacyTitle")}</AccentHeading>
        <p className="mt-3 max-w-[62ch] leading-relaxed text-background/80 dark:text-muted-foreground">{t("home.privacyBody")}</p>
        <div className="mt-6 flex flex-wrap items-center gap-x-6 gap-y-3">
          <button className="btn btn--primary" onClick={() => navigate("/privacy")}>{t("home.privacyLink")} <ArrowUpRight className="icon-flip" size={15} /></button>
          {(["p5a.noUploadsTitle", "p5a.privacyNoSignup", "p5a.privacyLocalHistory"] as const).map((key) => (
            <span key={key} className="inline-flex items-center gap-2 text-sm font-medium [&_svg]:text-primary"><ShieldCheck size={16} /> {t(key)}</span>
          ))}
        </div>
      </section>

      <footer className="mt-16 flex flex-wrap items-center gap-x-6 gap-y-3 border-t border-border pt-6 pb-4">
        <button className="inline-flex items-center gap-2 text-[17px] font-semibold tracking-tight" dir="ltr" onClick={() => navigate("/")}>
          <span className="grid size-7 place-items-center rounded-md bg-primary text-[13px] font-bold text-primary-foreground">T</span>
          Tool<em className="not-italic text-accent-ink">Kit</em>
        </button>
        <span className="micro">{t("home.footer")}</span>
        <nav className="ms-auto flex flex-wrap gap-x-5 gap-y-2" aria-label={t("home.footerNav")}>
          <button className="link" onClick={() => navigate("/privacy")}>{t("nav.privacy")}</button>
          <button className="link" onClick={() => navigate("/settings")}>{t("nav.settings")}</button>
          <button className="link" onClick={() => navigate("/contact")}>{t("nav.contact")}</button>
          <button className="link" onClick={() => navigate("/shortcuts")}>{t("nav.shortcuts")}</button>
          <a className="link inline-flex items-center gap-1.5" href="https://buymeacoffee.com/sakshammittal" target="_blank" rel="noreferrer" aria-label="Buy me a coffee (opens in a new tab)">
            <Coffee size={15} aria-hidden="true" /> Buy me a coffee
          </a>
        </nav>
      </footer>
    </>
  );
}
