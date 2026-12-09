# Contributing

Thank you for helping improve ToolKit.

## Before you start

- Search existing issues first.
- For a large change, open an issue with the proposed approach before writing code.
- All tools must run locally. Do not add an upload endpoint, account system, or third-party runtime asset. Where Cloudflare Web Analytics is enabled for the host, the page loads its script from static.cloudflareinsights.com and sends page-view beacons to cloudflareinsights.com. The Content Security Policy allows no other third-party origin. Tool files and their contents stay in the browser and are not stored, except small preview thumbnails.

## Development

```bash
npm install
npm run dev
```

Run the full check before opening a pull request:

```bash
npm run verify
```

This validates the catalog, types, unit tests, production build, static routes, service worker, and 1,745 browser tests.

## Tool changes

A tool has three parts:

1. A catalog row in `src/core/registry.ts`. Regenerate it with `node scripts/validate-catalog.mjs --generate` after editing the source data or family rules in `scripts/validate-catalog.mjs`.
2. A pure implementation in `src/features/<family>/<impl-id>.ts`. It default-exports a `ToolImplementation` and must work in a Web Worker: no top-level DOM access.
3. An optional custom view in `src/features/<family>/<impl-id>.surface.tsx`.

Every implementation must honor `context.signal`, report progress for long work, and throw a specific error for invalid input. Never echo input as a result for a transform tool.

## Pull requests

- Keep changes focused and explain the user-visible result.
- Add or update tests for new behavior.
- Update `README.md` when capability limits change.
- Use clear commit messages in the imperative mood.

## Code style

- TypeScript with strict settings. No `any` without a reason.
- One component per file. Prefer existing primitives in `src/ui/components/Primitives.tsx`.
- Follow the tokens in `src/styles/tokens.css`. Do not introduce a second design system.
- Keep UI copy short and sentence case. Never claim a capability the browser cannot provide.

The browser video-quality tests require the FFmpeg CLI with the VP8 encoder
(`libvpx`) on PATH. They generate a synthetic clip locally; no media download
or FFmpeg installation is needed by the shipped app.
