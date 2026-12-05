import type { CSSProperties } from "react";
import { ArrowRight, ArrowUpRight, BookOpen, Heart, Image as ImageIcon, LockKeyhole, Search as SearchIcon, ShieldCheck, Star } from "lucide-react";
import type { CategoryId, ToolSpec } from "../../core/types";
import { asset } from "../../core/routes";
import { registry } from "../lib/bridge";
import { folderToolCount, publicToolCount, visibleCategories } from "../lib/catalogCounts";
import { categoryIcon, toolIcon } from "../lib/categoryMeta";
import { useApp } from "../lib/context";
import { bytes, fileExtension, timeAgo } from "../lib/format";
import { searchShortcut } from "../lib/platform";
import { AccentHeading, CategoryBadge, CoverArt, SectionHead, StatStrip, ToolRow } from "../components/Primitives";
import { UniversalDrop } from "../components/UniversalDrop";

export function Home() {
  const api = registry();
  // Categories with no tools (Career) are hidden until they have tools.
  const categories = visibleCategories(api.CATEGORY_META);
  const toolCount = publicToolCount(api.TOOLS);
  const { t, navigate, favorites, recentFiles, locale, openTool, openCategory, setPaletteOpen, toggleFavorite } = useApp();
  const resolve = (id: string) => api.findTool(id) ?? api.TOOLS.find((tool) => tool.id === id);
  const quick = (api.FEATURED_IDS.length ? api.FEATURED_IDS : ["image-compress", "json-studio", "regex-tester", "pdf-merge", "word-counter", "qr-generator", "color-tools", "unit-converter"])
    .map(resolve).filter(Boolean) as ToolSpec[];
  const quickTools = [...quick, ...api.TOOLS.filter((tool) => tool.quick && !quick.includes(tool))].slice(0, 12);
  const mostUsed = (api.MOST_USED_IDS.length >= 16 ? api.MOST_USED_IDS : [
    ...api.MOST_USED_IDS,
    "pdf-to-text", "image-to-pdf", "case-converter", "url-encoder",
  ]).map(resolve).filter(Boolean) as ToolSpec[];
  const favoriteTools = favorites.map(resolve).filter(Boolean) as ToolSpec[];
  const launchCategories = ["media", "images", "pdf", "data", "developer", "files", "utilities"]
    .map((id) => categories.find((category) => category.id === id))
    .filter(Boolean);

  return (
    <>
      <section className="hero">
        <div className="hero__copy">
          <p className="eyebrow micro"><span className="pulse-dot" /> {t("home.eyebrow")} · {t("status.ready")}</p>
          <AccentHeading as="h1" className="display-xl">{t("home.heroTitle")}</AccentHeading>
          <p className="lede">{t("home.lede")}</p>
          <div className="hero__actions">
            <a className="btn btn--primary" href="#browse">
              {t("home.browseTools", { count: toolCount })} <ArrowRight className="icon-flip" size={16} />
            </a>
            <button className="btn btn--quiet" onClick={() => navigate("/favorites")}>
              {t("home.yourTools")} <Star size={15} />
            </button>
          </div>
        </div>
        <figure className="hero__workbench card graph-paper">
          <img className="hero__art hero__art--light" src={asset("/art/hero.webp")} alt="" decoding="async" />
          <img className="hero__art hero__art--dark" src={asset("/art/hero-dark.webp")} alt="" decoding="async" />
          <figcaption className="hero__workbench-foot">
            <span className="pulse-dot" />
            <span className="micro">{t("home.localByDesign")} · {t("home.noAccountNoUpload")}</span>
          </figcaption>
        </figure>
        <div className="hero__drop">
          <UniversalDrop />
        </div>
      </section>

      <div className="mac-launcher card">
        <div className="mac-launcher__copy">
          <p className="micro">Toolkit Love</p>
        </div>
        <button className="mac-launcher__search" onClick={() => setPaletteOpen(true)}>
          <span className="mac-launcher__search-icon"><SearchIcon /></span>
          <span>{t("palette.placeholder")}</span>
          <kbd>{searchShortcut()}</kbd>
        </button>
        <div className="mac-launcher__categories" role="group" aria-label={t("nav.categories")}>
          {launchCategories.map((category) => {
            if (!category) return null;
            const Icon = categoryIcon(category.id);
            return (
              <button key={category.id} className="mac-launcher__category" onClick={() => openCategory(category.id)}>
                <Icon size={15} />
                <span>{category.label}</span>
                <small>{folderToolCount(api.toolsForCategory, category.id)}</small>
              </button>
            );
          })}
        </div>
      </div>

      <section className="section section--tight" aria-label={t("home.workspaceNumbers")}>
        <StatStrip items={[
          { value: String(toolCount), label: t("common.tools") },
          { value: String(categories.length), label: t("nav.categories") },
          { value: "0", label: t("home.statUploads") },
        ]} />
      </section>

      <section className="section">
        <SectionHead title={t("home.quick")} detail={t("home.quickActionsDetail")} />
        <div className="quick-grid">
          {quickTools.map((tool, index) => {
            const Icon = toolIcon(tool);
            return (
              <button
                key={tool.id}
                data-qa="card-lift" className={`quick-card card card--lift${tool.featured ? " is-featured" : ""}`}
                onClick={() => openTool(tool.id)}
              >
                <span className="quick-card__index micro">{String(index + 1).padStart(2, "0")}</span>
                <span className="quick-card__icon"><Icon size={17} /></span>
                <strong className="tile-title">{tool.name}</strong>
                <span className="muted">{tool.description}</span>
                <span className="quick-card__foot micro">{t("action.open")} <ArrowUpRight className="icon-flip" size={12} /></span>
              </button>
            );
          })}
        </div>
      </section>

      <section className="section">
        <SectionHead title={t("home.recent")} detail={t("home.recentFilesDetail")} />
        {recentFiles.length ? (
          <div className="recent-files card">
            {recentFiles.slice(0, 6).map((record) => (
              <div className="recent-file" key={record.id}>
                <span className="recent-file__thumb">
                  {record.thumb ? <img src={record.thumb} alt="" /> : <ImageIcon size={18} />}
                </span>
                <span className="recent-file__body">
                  <strong>{record.name}</strong>
                  <span className="micro">{fileExtension(record.name)} · {bytes(record.size)} · {timeAgo(record.openedAt, locale)}</span>
                </span>
                <CategoryBadge id={(registry().findTool(record.toolId)?.category ?? "images") as CategoryId} />
              </div>
            ))}
          </div>
        ) : (
          <div className="recent-files recent-files--empty card">
            <span className="recent-files__empty-icon"><BookOpen size={20} /></span>
            <div><strong>{t("home.noRecentTitle")}</strong><p className="muted">{t("home.noRecentBody")}</p></div>
            <button className="btn btn--quiet btn--sm" onClick={() => navigate("/recent")}>{t("home.seeRecentTools")}</button>
          </div>
        )}
      </section>

      <section className="section">
        <SectionHead
          title={t("home.yourTools")}
          detail={t("home.favoritesDetail")}
          action={<button className="link" onClick={() => navigate("/favorites")}>{t("home.allFavorites")} <ArrowUpRight className="icon-flip" size={13} /></button>}
        />
        {favoriteTools.length ? (
          <div className="your-tools card">
            {favoriteTools.slice(0, 5).map((tool) => <ToolRow key={tool.id} tool={tool} showCategory pinned />)}
          </div>
        ) : (
          <div className="your-tools your-tools--empty card">
            <div className="your-tools__heart"><Heart size={22} /></div>
            <div><strong className="tile-title">{t("home.starTitle")}</strong><p className="muted">{t("home.starBody")}</p></div>
            <div className="your-tools__suggest">
              {quickTools.slice(0, 3).map((tool) => (
                <button key={tool.id} className="chip" onClick={() => toggleFavorite(tool.id)}><Star size={13} /> {tool.name}</button>
              ))}
            </div>
          </div>
        )}
      </section>

      <section className="section">
        <SectionHead
          title={t("home.mostUsed")}
          detail={t("home.mostUsedDetail")}
          action={<button className="link" onClick={() => navigate("/recent")}>{t("nav.recent")} <ArrowUpRight className="icon-flip" size={13} /></button>}
        />
        <div className="most-used">
          {mostUsed.slice(0, 16).map((tool, index) => (
            <button key={tool.id} data-qa="card-lift" className="most-used__item card--lift" onClick={() => openTool(tool.id)}>
              <span className="micro tnum">{String(index + 1).padStart(2, "0")}</span>
              <strong>{tool.name}</strong>
              <span className="muted">{registry().CATEGORY_META.find((category) => category.id === tool.category)?.label ?? tool.category}</span>
              <ArrowUpRight className="icon-flip" size={15} />
            </button>
          ))}
        </div>
      </section>

      <section className="section" id="browse">
        <SectionHead
          title={t("home.browse")}
          detail={t("home.browseDetail", { count: categories.length })}
        />
        <p className="muted micro">{t("home.foldersNote")}</p>
        <div className="folder-grid">
          {categories.map((category, position) => (
            <button key={category.id} className="folder-card" onClick={() => navigate(`/${category.id}`)} style={{ "--tint": category.tint } as CSSProperties}>
              <CoverArt category={category.id} label={category.label} />
              <div className="folder-card__body">
                <span className="micro tnum">{String(position + 1).padStart(2, "0")} / {categories.length}</span>
                <strong className="tile-title">{category.label}</strong>
                <span className="muted">{category.description}</span>
                <span className="folder-card__foot micro"><span className="tnum">{folderToolCount(api.toolsForCategory, category.id)}</span> {t("common.tools").toLowerCase()} <ArrowRight className="icon-flip" size={13} /></span>
              </div>
            </button>
          ))}
        </div>
      </section>

      <section className="section privacy-band">
        <div className="privacy-band__copy">
          <p className="micro"><LockKeyhole size={13} /> {t("home.privacyBand")}</p>
          <AccentHeading as="h2">{t("pages.privacyTitle")}</AccentHeading>
          <p className="lede">{t("home.privacyBody")}</p>
          <button className="btn btn--quiet" onClick={() => navigate("/privacy")}>{t("home.privacyLink")} <ArrowUpRight className="icon-flip" size={15} /></button>
        </div>
        <div className="privacy-band__marks">
          {(["p5a.noUploadsTitle", "p5a.privacyNoSignup", "p5a.privacyLocalHistory"] as const).map((key) => (
            <span key={key}><ShieldCheck size={16} /> {t(key)}</span>
          ))}
        </div>
      </section>

      <footer className="site-footer">
        <button className="wordmark" dir="ltr" onClick={() => navigate("/")}>local<i>.</i>kit</button>
        <span className="micro">{t("home.footer")}</span>
        <nav aria-label={t("home.footerNav")}>
          <button className="link" onClick={() => navigate("/privacy")}>{t("nav.privacy")}</button>
          <button className="link" onClick={() => navigate("/settings")}>{t("nav.settings")}</button>
          <button className="link" onClick={() => navigate("/contact")}>{t("nav.contact")}</button>
          <button className="link" onClick={() => navigate("/shortcuts")}>{t("nav.shortcuts")}</button>
        </nav>
      </footer>
    </>
  );
}
