import { asset, href } from "../../core/routes";
import { useApp } from "../lib/context";

/**
 * Shown for URLs that match no route. It renders inside the app shell,
 * so the page's main landmark comes from the shell, not from this view.
 */
export function NotFound() {
  const { t, locale } = useApp();
  const home = href("/", locale);
  return (
    <section className="not-found card mx-auto mt-10 flex max-w-2xl flex-col items-center gap-4 px-6 py-10 text-center" aria-labelledby="not-found-title">
      <img
        className="w-full max-w-[460px] rounded-lg"
        src={asset("/art/not-found.webp")}
        alt={t("notFound.artAlt")}
        width={1152}
        height={864}
        loading="eager"
        decoding="async"
      />
      <p className="micro">404</p>
      <h1 id="not-found-title">{t("notFound.title")}</h1>
      <p className="lede">{t("notFound.detail")}</p>
      <div className="flex flex-wrap justify-center gap-3">
        <a className="btn btn--primary" href={home}>{t("notFound.home")}</a>
        <a className="btn btn--quiet" href={`${home}#browse`}>{t("notFound.browse")}</a>
      </div>
    </section>
  );
}
