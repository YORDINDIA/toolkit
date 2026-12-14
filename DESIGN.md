# Design direction

<!-- impeccable:design-schema 1 -->

## Product surface

Operate. The first screen is a working toolbox, not a marketing page. Home carries a compact hero, a universal drop card, and a compact map of tools. The drop card stays above the fold at 1440x900 and 390x844.

## Visual world

ToolKit uses the Watermelon UI system (https://ui.watermelon.sh/, MIT licensed, adapted with attribution). Neutral surfaces, hairline borders, and one lime accent. Light: background `#ffffff`, foreground `#0a0a0a`, card `#ffffff`, secondary `#f4f4f5`, muted `#f5f5f5`, muted-foreground `#525252`, border `#e5e5e5`, radius `.625rem`, sidebar `#fafafa` with sidebar-primary `#f05100`. Dark: background `#0a0a0a`, card `#171717`, secondary `#27272a`, border `rgba(255,255,255,.10)`, sidebar-primary `#fe6e00`. Primary is lime `#80cd00` in both themes.

Typography: self-hosted Inter Variable for UI and display, JetBrains Mono for metadata and code. No CDN. For zh, ja, hi, and ar, system fonts render the script, and Inter covers Latin text. No font downloads.

State colors:

- Focus: `--focus` is `#4b7d00` in light and `#80cd00` in dark. Use it for focus rings. Lime `#80cd00` never carries small text on white. Text accents use `#457000` in light and `#a3e635` in dark.
- Field borders: `--field-line` is `#8a8a8a` in light and `#737373` in dark. Controls use the field-line token and meet 3:1 on every surface. Cards and tiles use the decorative `--border` hairline.
- Warnings: `--warning` is `#b45309` in light and `#fbbf24` in dark. Warning text uses `--warning-ink`: `#92400e` in light and `#fbbf24` in dark. Warning tint uses `--warning-soft`.
- `--rule` and `--rule-2` are decorative only. Do not use them for field borders or focus.

## Composition

- 260px sidebar on desktop, collapsible to a 64px icon rail. Bottom tab bar at 900px and below.
- Breakpoints: 1180px (workspace stacks), 900px (sidebar hides, bottom tabs), 720px (compact top bar), 620px (one-column phone layout).
- The web page starts at the viewport edge with no simulated window frame. The 56px toolbar includes breadcrumbs, search field, language picker, Local badge, theme toggle.
- Home: compact introduction, file drop with recommendations after input, saved tools when present, quick actions, recent files, most used, browse map, privacy band, footer. The first quick action is visible without scrolling on a first visit at 1440x900 and 390x844.
- Category pages: tinted hero card, filterable directory with sort and input-kind chips, featured cards, popular links.
- Tool pages: breadcrumb, options panel, live preview, output, copy/export, progress and cancel; below it honest how-to and FAQ copy.
- Category cards use tinted icon tiles with lucide icons.

## Signature move

The local status mark is a small lime dot that fires once when a tool becomes ready. It is a state indicator, not decoration.

## Interaction

Standard buttons, inputs, tabs, tables, and dialogs. Command palette (`Cmd/Ctrl+K`), `/` to search, `Cmd/Ctrl+O` open, `Cmd/Ctrl+V` paste, `Shift+?` shortcuts, Escape to dismiss. Visible focus, keyboard navigation, reduced motion, readable sizes, WCAG AA contrast, honest empty/loading/success/error states. Motion follows the OS setting only. There is no in-app toggle.

Direction: layouts use logical properties. `--dir` is 1 in LTR and -1 in RTL, and offsets multiply by it. Directional icons, such as arrows and chevrons, carry the `icon-flip` class and mirror in RTL.

## Artwork

Hero and spot surfaces use generated illustrations.

- Medium: flat vector spot illustration, bold simple shapes, clean outlines, solid flat colours. No gradients, glow, blur, 3D, or photorealism. No text, letters, numbers, logos, or writing-like lines inside images.
- Palette: per category. Background is the category tint, filled edge to edge. Subject shapes use the deep category accent, with one lighter secondary accent and white. Home illustrations use neutral surfaces with the lime accent.
- Tool icons: a generated 256x256 WebP icon for 542 of 546 tools at `public/icons/<tool-id>.webp` (at most 25 KB). Icons are runtime-cached by the service worker and are not precached. The manifest is `scripts/icon-manifest.json`; `scripts/gen_art.py` regenerates icons. Four tools have no generated icon and render the lucide tile instead: `css-noise-generator`, `windows-window-frame`, `pattern-generator`, and `css-pattern-generator` (`scripts/icon-fallbacks.json`). Any icon that fails to load also falls back to the lucide tile. In dark mode generated icons render as pale tiles; each icon is self-contained and remains legible.
- Chrome art: `/art/home-hero.webp`, `/art/category-<id>.webp` per category, and spot illustrations in `/art/` (drop, privacy, settings, contact, empty, no-match, not-found). The settings, contact, and not-found illustrations carry descriptive alt text. Other images use empty alt text. Art never sits under text.
- Generation: Agnes AI (`agnes-image-2.5-flash`) via `~/.claude/skills/agnes-ai/scripts/agnes.py`, key from `AGNES_AI_API_KEY` in `~/.zshrc`. Convert finals to WebP with cwebp.

## Brand commitments

Original brand `ToolKit` at `toolkit.love`. Watermelon UI components are adapted under the MIT license. Do not copy third-party branding or artwork. Feature parity and design craft only.
