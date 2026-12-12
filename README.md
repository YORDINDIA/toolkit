# ToolKit

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)

**546 free browser tools. No sign-up. No upload. Your files stay on your device.**

[Live demo](https://toolkit.love/) · [Report a bug](https://github.com/YORDINDIA/toolkit/issues/new/choose) · [Contributing](CONTRIBUTING.md)

ToolKit edits images, PDFs, CSV and JSON, code, text, files, audio, video, and business documents directly in the browser. Files are read by the tab, processed in memory or a Web Worker, and downloaded with a Blob URL. There is no server-side processing, account, or file upload endpoint. Where Cloudflare Web Analytics is enabled for the host, the page loads its script from static.cloudflareinsights.com and sends page-view beacons to cloudflareinsights.com. The Content Security Policy allows no other third-party origin. Tool files and their contents stay in the browser and are not stored, except small preview thumbnails.

## Why use it

- **Private by design.** Zero uploads. Only optional local metadata is stored in IndexedDB.
- **Broad coverage.** 546 tools across 13 categories, with cross-listed tools and 8 locales.
- **Works offline.** The service worker caches the static site and every tool route after the first visit.
- **Keyboard fast.** `Cmd/Ctrl+K` search, `Ctrl+Option+Space` launcher, `Cmd/Ctrl+O` open, `Cmd/Ctrl+V` paste, `Shift+?` shortcuts.
- **Accessible.** WCAG A/AA checked in light and dark themes, with reduced-motion support.

## Quick start

```bash
npm install
npm run dev
```

Open `http://localhost:5173`.

Build the native macOS app bundle:

```bash
npm run build:mac
open "dist-mac/ToolKit.app"
```

The bundle uses the same Vite build in a SwiftUI/WKWebView window and keeps tool processing local to the Mac. URL video downloads are explicit network actions.
The native `Mac Tools` menu adds Keep Awake, local audio cleanup, video merge, audio replacement, SRT subtitle burn-in, URL video downloads, Vision OCR, on-device audio transcription and dictation (supported system languages only; no cloud fallback), Spotlight file search, Apple Intelligence clipboard summaries on macOS 26+, local AI model downloads, FFmpeg setup, output folder selection, and macOS 15+ Translation clipboard support.

Production check:

```bash
npm run verify
npm run preview
```

`npm run verify` runs catalog validation, TypeScript, 363 unit tests, a production build, 4,528 static route pages, and the Playwright browser suite (1,758 tests at the current revision). It also checks that no external network request is made, that offline routes render, and that axe reports zero WCAG A/AA violations.

## Structure

- `src/core/` — shared contracts, tool registry, strict runner dispatch, IndexedDB storage, search, shortcuts, i18n, typed Web Worker bridge.
- `src/ui/` — shell, home dashboard, category and tool pages, command palette, workspace, settings, privacy, responsive styles.
- `src/features/` — tool implementations grouped by domain. Dedicated modules default-export the tool function; grouped tools dispatch through `scripts/impl-aliases.json` to a shared helper. Optional `*.surface.tsx` files provide custom React views.
- `src/core/impl-manifest.generated.ts` and `surface-manifest.generated.ts` — generated from `src/features/` and `scripts/impl-aliases.json` by `npm run generate:impls`.
- `scripts/` — catalog validation, implementation manifest generation, static route prerendering, and sitemap generation.
- `public/art/` — original artwork generated with Agnes AI.
- `reports/` — research, design, audit, and QA reports.

## Deployment

The site deploys to Cloudflare Workers at <https://toolkit.love/>. Wrangler reads `wrangler.jsonc` and serves the static assets in `dist/`, which `npm run build` creates. Deploy with Wrangler using `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` from the local `.env` file. Do not push to `main` without approval.

## Honest limits

Some browser and library limits are surfaced as explicit errors instead of silent fallbacks:

- HTTP Client builds and previews request code; it sends no network request. This keeps the no-upload guarantee absolute.
- `pdf-protect`, `pdf-change-password`, and `pdf-restrict` throw a specific unsupported error because `pdf-lib` has no write-side encryption. `pdf-unlock` handles empty-password documents and reports other passwords honestly.
- The browser build has no offline OCR. PDF text extraction reads the existing text layer. The native macOS bundle adds Vision OCR for image files.
- Native file search uses Spotlight filename and indexed-text matching. On macOS 14+, it also uses the installed Natural Language embedding model to rank results by meaning. It does not download a model automatically.
- Native URL video downloads use an installed `yt-dlp` runtime and optional FFmpeg. The app asks before sending the URL to the source site, can embed available subtitles, and saves the result in the selected output folder.
- Native Mac Tools can download the local semantic-search model, install FFmpeg through Homebrew after confirmation, and save future native results in a selected output folder.
- JWT signing and verification are HMAC-only; RS/PS/ES/EdDSA tokens are decoded but not verified.
- Video re-encoding uses `MediaRecorder` with codec probing; browsers without the requested encoder get a clear error. Camera, microphone, and screen tools request permission only after a click.
- Very large inputs are limited by the memory available to the browser tab.

## Contributing and security

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request. Report vulnerabilities through a private security advisory as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © YORDINDIA
