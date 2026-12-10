# Implementation map (generated)

Source of truth: `src/core/registry.ts`. Regenerate with `node scripts/validate-catalog.mjs --generate`.
Each impl id maps to a dedicated feature module or a shared helper alias in `scripts/impl-aliases.json`.
An impl may be owned by one agent only; cross-category aliases share that module.

Distinct impl ids: 117. Tools: 546.

## By owner

### images-design (41 modules)

`background-generator`, `batch-images`, `browser-mockup`, `code-to-image`, `color-tools`, `contact-sheet`, `contrast-checker`, `css-shadow`, `favicon-generator`, `font-pairing`, `gif-maker`, `image-border`, `image-color-blindness`, `image-combine`, `image-compare`, `image-compress`, `image-convert`, `image-crop`, `image-dimensions`, `image-effects`, `image-metadata`, `image-palette`, `image-redact`, `image-resize`, `image-rotate`, `image-split`, `image-to-ascii`, `image-to-base64`, `image-viewer`, `image-watermark`, `meme-generator`, `photo-editor`, `pixelate-image`, `placeholder-image`, `px-to-rem`, `remove-background`, `remove-metadata`, `screenshot-studio`, `sprite-sheet-generator`, `svg-tools`, `webcam-photo`

### text-data-dev (31 modules)

`base64`, `case-converter`, `cron-helper`, `csv-studio`, `diff-checker`, `extract-urls`, `fancy-text-generator`, `find-replace`, `gitignore-generator`, `hex-encoder`, `html-entities`, `html-formatter`, `html-playground`, `http-client`, `http-status`, `json-studio`, `lorem-ipsum`, `markdown-editor`, `mock-data-generator`, `regex-tester`, `sql-formatter`, `statistics-calculator`, `subnet-calculator`, `text-analyzer`, `text-cleaner`, `timestamp-converter`, `timezone-converter`, `url-parser`, `user-agent`, `xml-formatter`, `yaml-formatter`

### pdf-files-security (27 modules)

`batch-rename`, `encrypt-file`, `encrypt-text`, `exif-viewer`, `file-inspector`, `hash-generator`, `images-to-pdf`, `jwt-decoder`, `key-pair-generator`, `password-generator`, `pdf-annotate`, `pdf-compare`, `pdf-compress`, `pdf-inspector`, `pdf-merge`, `pdf-presentation`, `pdf-redact`, `pdf-split`, `pdf-studio`, `pdf-to-images`, `pdf-to-text`, `pdf-unlock`, `text-redactor`, `text-to-pdf`, `totp-generator`, `uuid-generator`, `zip-tool`

### media-utils-business-social (18 modules)

`audio-inspector`, `audio-trimmer`, `barcode-generator`, `bmi-calculator`, `caption-formatter`, `compound-interest`, `gif-maker-media`, `invoice-generator`, `qr-generator`, `random-number`, `scientific-calculator`, `screen-recorder`, `social-image-maker`, `stopwatch`, `time-calculator`, `tone-generator`, `unit-converter`, `video-inspector`

## Full impl-family mapping

| Impl id | Owner | Aliases (canonical slug = impl id when alone) |
| --- | --- | --- |
| `audio-inspector` | media-utils-business-social | **audio-inspector**, audio-waveform `{"op":"audio-waveform"}`, audio-spectrogram `{"op":"audio-spectrogram"}` |
| `audio-trimmer` | media-utils-business-social | **audio-trimmer**, audio-volume `{"op":"audio-volume"}`, audio-fade `{"op":"audio-fade"}`, audio-speed `{"op":"audio-speed"}`, audio-tempo `{"op":"audio-tempo"}`, audio-pitch `{"op":"audio-pitch"}`, reverse-audio `{"op":"reverse-audio"}`, normalize-audio `{"op":"normalize-audio"}`, remove-silence `{"op":"remove-silence"}`, stereo-to-mono `{"op":"stereo-to-mono"}`, audio-converter `{"op":"audio-converter"}`, audio-joiner `{"op":"audio-joiner"}` |
| `background-generator` | images-design | **background-generator**, mesh-gradient-generator `{"mode":"mesh-gradient-generator"}`, pattern-generator `{"mode":"pattern-generator"}`, noise-texture-generator `{"mode":"noise-texture-generator"}`, css-pattern-generator `{"mode":"css-pattern-generator"}`, gradient-generator `{"mode":"gradient-generator"}`, css-noise-generator `{"mode":"css-noise-generator"}` |
| `barcode-generator` | media-utils-business-social | **barcode-generator**, ean-barcode `{"format":"ean13"}`, upc-barcode `{"format":"upca"}` |
| `base64` | text-data-dev | **base64**, base64-decode `{"mode":"decode"}` |
| `batch-images` | images-design | **batch-images** |
| `batch-rename` | pdf-files-security | **batch-rename** |
| `bmi-calculator` | media-utils-business-social | **bmi-calculator**, calorie-calculator `{"mode":"calorie-calculator"}`, age-calculator `{"mode":"age-calculator"}`, pace-calculator `{"mode":"pace-calculator"}` |
| `browser-mockup` | images-design | **browser-mockup**, macos-window-frame `{"frame":"macos-window-frame"}`, windows-window-frame `{"frame":"windows-window-frame"}`, phone-mockup `{"frame":"phone-mockup"}`, laptop-mockup `{"frame":"laptop-mockup"}` |
| `caption-formatter` | media-utils-business-social | **caption-formatter**, line-break-formatter `{"mode":"line-break-formatter"}`, hashtag-formatter `{"mode":"hashtag-formatter"}`, thread-splitter `{"mode":"thread-splitter"}` |
| `case-converter` | text-data-dev | camel-case `{"case":"camel"}`, pascal-case `{"case":"pascal"}`, snake-case `{"case":"snake"}`, kebab-case `{"case":"kebab"}`, slug-generator `{"case":"slug"}`, constant-case `{"case":"constant"}`, dot-case `{"case":"dot"}`, path-case `{"case":"path"}`, lowercase `{"case":"lower"}`, uppercase `{"case":"upper"}`, title-case `{"case":"title"}`, sentence-case `{"case":"sentence"}`, **case-converter** |
| `code-to-image` | images-design | **code-to-image**, og-image-maker `{"source":"og"}` |
| `color-tools` | images-design | **color-tools**, palette-generator `{"mode":"palette"}` |
| `compound-interest` | media-utils-business-social | **compound-interest**, percentage-calculator `{"mode":"percentage-calculator"}`, percentage-change `{"mode":"percentage-change"}`, ratio-calculator `{"mode":"ratio-calculator"}`, cagr-calculator `{"mode":"cagr-calculator"}`, loan-calculator `{"mode":"loan-calculator"}`, emi-calculator `{"mode":"emi-calculator"}`, discount-calculator `{"mode":"discount-calculator"}`, tip-calculator `{"mode":"tip-calculator"}`, simple-interest `{"mode":"simple-interest"}`, sip-calculator `{"mode":"sip-calculator"}`, inflation-calculator `{"mode":"inflation-calculator"}`, savings-goal `{"mode":"savings-goal"}`, rule-of-72 `{"mode":"rule-of-72"}`, unit-price `{"mode":"unit-price"}`, vat-calculator `{"mode":"vat-calculator"}`, split-bill `{"mode":"split-bill"}`, proportion-calculator `{"mode":"proportion-calculator"}`, mortgage-calculator `{"mode":"mortgage-calculator"}`, fuel-cost-calculator `{"mode":"fuel-cost-calculator"}`, electricity-cost-calculator `{"mode":"electricity-cost-calculator"}`, salary-calculator `{"mode":"salary-calculator"}`, roi-calculator `{"mode":"roi-calculator"}`, freelance-rate-calculator `{"mode":"freelance-rate-calculator"}`, profit-margin `{"mode":"profit-margin"}`, markup-calculator `{"mode":"markup-calculator"}`, break-even-calculator `{"mode":"break-even-calculator"}`, revenue-calculator `{"mode":"revenue-calculator"}`, commission-calculator `{"mode":"commission-calculator"}`, roas-calculator `{"mode":"roas-calculator"}`, conversion-rate `{"mode":"conversion-rate"}`, ctr-calculator `{"mode":"ctr-calculator"}`, cpm-calculator `{"mode":"cpm-calculator"}`, cpc-calculator `{"mode":"cpc-calculator"}` |
| `contact-sheet` | images-design | **contact-sheet** |
| `contrast-checker` | images-design | **contrast-checker** |
| `cron-helper` | text-data-dev | **cron-helper** |
| `css-shadow` | images-design | **css-shadow**, border-radius `{"mode":"border-radius"}`, type-scale `{"mode":"type-scale"}`, spacing-calculator `{"mode":"spacing-calculator"}`, text-shadow-generator `{"mode":"text-shadow-generator"}`, glassmorphism-generator `{"mode":"glassmorphism-generator"}`, neumorphism-generator `{"mode":"neumorphism-generator"}`, neo-brutalism-generator `{"mode":"neo-brutalism-generator"}`, css-button-generator `{"mode":"css-button-generator"}`, css-blob-generator `{"mode":"css-blob-generator"}`, responsive-font-calculator `{"mode":"responsive-font-calculator"}` |
| `csv-studio` | text-data-dev | **csv-studio**, csv-analyzer `{"view":"columns"}`, csv-cleaner `{"view":"clean"}`, csv-chart `{"view":"chart"}`, csv-duplicates `{"view":"duplicates"}`, csv-missing `{"view":"missing"}`, csv-split-column `{"view":"split"}`, csv-merge-columns `{"view":"merge"}`, csv-sort-filter `{"view":"sort"}`, csv-to-json `{"view":"json"}`, json-to-csv `{"view":"from-json"}`, tsv-to-csv `{"view":"from-tsv"}`, csv-to-tsv `{"view":"tsv"}`, csv-delimiter-converter `{"view":"delimiter"}`, csv-validator `{"view":"validate"}`, csv-formatter `{"view":"format"}`, csv-to-sql `{"view":"sql"}`, json-to-sql `{"view":"sql"}` |
| `diff-checker` | text-data-dev | **diff-checker**, text-diff `{"mode":"text-diff"}`, markdown-diff `{"mode":"markdown-diff"}` |
| `encrypt-file` | pdf-files-security | **encrypt-file**, decrypt-file `{"mode":"decrypt"}` |
| `encrypt-text` | pdf-files-security | **encrypt-text**, decrypt-text `{"mode":"decrypt"}` |
| `exif-viewer` | pdf-files-security | **exif-viewer**, exif-remover `{"mode":"remove"}` |
| `extract-urls` | text-data-dev | **extract-urls**, extract-emails `{"kind":"extract-emails"}`, extract-hashtags `{"kind":"extract-hashtags"}`, extract-mentions `{"kind":"extract-mentions"}`, markdown-link-extractor `{"kind":"markdown-link-extractor"}`, extract-numbers `{"kind":"extract-numbers"}`, extract-phone-numbers `{"kind":"extract-phone-numbers"}` |
| `fancy-text-generator` | text-data-dev | **fancy-text-generator**, bold-text-generator `{"style":"bold-text-generator"}`, italic-text-generator `{"style":"italic-text-generator"}`, cursive-text-generator `{"style":"cursive-text-generator"}`, strikethrough-text `{"style":"strikethrough-text"}`, upside-down-text `{"style":"upside-down-text"}`, small-caps-text `{"style":"small-caps-text"}`, bubble-text `{"style":"bubble-text"}`, fancy-to-plain-text `{"style":"fancy-to-plain-text"}` |
| `favicon-generator` | images-design | **favicon-generator**, text-favicon `{"source":"text"}`, image-to-ico `{"source":"file"}`, app-icon-generator `{"source":"app"}` |
| `file-inspector` | pdf-files-security | hex-viewer `{"mode":"hex-viewer"}`, **file-inspector**, file-type-detector `{"mode":"file-type-detector"}`, file-size-analyzer `{"mode":"file-size-analyzer"}`, duplicate-files `{"mode":"duplicate-files"}`, file-compare `{"mode":"file-compare"}`, folder-inspector `{"mode":"folder-inspector"}` |
| `find-replace` | text-data-dev | **find-replace** |
| `font-pairing` | images-design | **font-pairing**, font-inspector `{"mode":"preview"}` |
| `gif-maker` | images-design | **gif-maker**, gif-frames `{"source":"frames"}` |
| `gif-maker-media` | media-utils-business-social | video-to-gif `{"source":"video"}`, **gif-maker-media** |
| `gitignore-generator` | text-data-dev | **gitignore-generator**, conventional-commit `{"mode":"conventional-commit"}`, git-branch-name `{"mode":"git-branch-name"}` |
| `hash-generator` | pdf-files-security | **hash-generator**, file-hash `{"source":"file"}` |
| `hex-encoder` | text-data-dev | **hex-encoder**, hex-decoder `{"mode":"hex-decoder"}`, binary-converter `{"mode":"binary-converter"}`, ascii-converter `{"mode":"ascii-converter"}`, octal-converter `{"mode":"octal-converter"}`, unicode-converter `{"mode":"unicode-converter"}`, code-point-converter `{"mode":"code-point-converter"}`, base32-encoder `{"mode":"base32-encoder"}`, rot13 `{"mode":"rot13"}`, morse-code `{"mode":"morse-code"}`, unicode-inspector `{"mode":"unicode-inspector"}`, ascii-table `{"mode":"ascii-table"}`, whitespace-visualizer `{"mode":"whitespace-visualizer"}` |
| `html-entities` | text-data-dev | **html-entities**, html-decode `{"mode":"html-decode"}`, strip-html-tags `{"mode":"strip-html-tags"}`, smart-quotes `{"mode":"smart-quotes"}` |
| `html-formatter` | text-data-dev | **html-formatter**, html-minifier `{"language":"html","mode":"minify"}`, css-formatter `{"language":"css","mode":"format"}`, css-minifier `{"language":"css","mode":"minify"}` |
| `html-playground` | text-data-dev | **html-playground**, css-playground `{"language":"css"}`, javascript-playground `{"language":"javascript"}` |
| `http-client` | text-data-dev | **http-client**, curl-converter `{"target":"curl-converter"}`, curl-generator `{"target":"curl-generator"}`, fetch-generator `{"target":"fetch-generator"}`, axios-generator `{"target":"axios-generator"}`, httpie-generator `{"target":"httpie-generator"}` |
| `http-status` | text-data-dev | **http-status**, mime-lookup `{"kind":"mime-lookup"}`, http-headers-reference `{"kind":"http-headers-reference"}`, git-commands `{"kind":"git-commands"}`, semver-calculator `{"kind":"semver-calculator"}`, semver-parser `{"kind":"semver-parser"}`, github-url-parser `{"kind":"github-url-parser"}` |
| `image-border` | images-design | **image-border**, rounded-corners `{"shape":"rounded"}`, circle-crop `{"shape":"circle"}` |
| `image-color-blindness` | images-design | **image-color-blindness**, color-blindness-simulator `{"mode":"palette"}` |
| `image-combine` | images-design | **image-combine**, screenshot-stitch-vertical `{"axis":"vertical"}`, screenshot-stitch-horizontal `{"axis":"horizontal"}` |
| `image-compare` | images-design | **image-compare** |
| `image-compress` | images-design | **image-compress**, image-optimizer `{"format":"webp","optimize":true}`, batch-compress `{"batch":true}` |
| `image-convert` | images-design | **image-convert**, batch-convert `{"batch":true}`, jpg-to-png `{"from":"jpg","to":"png"}`, png-to-jpg `{"from":"png","to":"jpg"}`, jpg-to-webp `{"from":"jpg","to":"webp"}`, png-to-webp `{"from":"png","to":"webp"}`, webp-to-jpg `{"from":"webp","to":"jpg"}`, webp-to-png `{"from":"webp","to":"png"}`, avif-to-jpg `{"from":"avif","to":"jpg"}`, avif-to-png `{"from":"avif","to":"png"}`, bmp-to-png `{"from":"bmp","to":"png"}`, gif-to-png `{"from":"gif","to":"png"}` |
| `image-crop` | images-design | **image-crop**, batch-crop `{"batch":true}` |
| `image-dimensions` | images-design | **image-dimensions** |
| `image-effects` | images-design | image-filters `{"effect":"image-filters"}`, **image-effects**, grayscale-image `{"effect":"grayscale-image"}`, sepia-filter `{"effect":"sepia-filter"}`, invert-image `{"effect":"invert-image"}`, duotone-generator `{"effect":"duotone-generator"}`, posterize-image `{"effect":"posterize-image"}`, threshold-image `{"effect":"threshold-image"}`, emboss-image `{"effect":"emboss-image"}`, edge-detection `{"effect":"edge-detection"}`, photo-to-sketch `{"effect":"photo-to-sketch"}`, halftone-generator `{"effect":"halftone-generator"}`, colorize-image `{"effect":"colorize-image"}`, vignette-effect `{"effect":"vignette-effect"}`, film-grain `{"effect":"film-grain"}`, blur-image `{"effect":"blur-image"}`, sharpen-image `{"effect":"sharpen-image"}`, gamma-correction `{"effect":"gamma-correction"}`, hue-shift `{"effect":"hue-shift"}`, solarize-image `{"effect":"solarize-image"}` |
| `image-metadata` | images-design | **image-metadata** |
| `image-palette` | images-design | color-extractor `{"mode":"colors"}`, **image-palette** |
| `image-redact` | images-design | **image-redact** |
| `image-resize` | images-design | **image-resize**, batch-resize `{"batch":true}` |
| `image-rotate` | images-design | **image-rotate**, image-transform `{"mode":"transform","batch":true}`, image-flip `{"mode":"flip","batch":false}`, batch-rotate `{"mode":"batch-rotate","batch":true}` |
| `image-split` | images-design | **image-split** |
| `image-to-ascii` | images-design | **image-to-ascii** |
| `image-to-base64` | images-design | **image-to-base64** |
| `image-viewer` | images-design | **image-viewer** |
| `image-watermark` | images-design | **image-watermark**, add-text-to-image `{"mode":"text"}` |
| `images-to-pdf` | pdf-files-security | **images-to-pdf** |
| `invoice-generator` | media-utils-business-social | **invoice-generator**, receipt-generator `{"kind":"receipt-generator"}`, quote-generator `{"kind":"quote-generator"}`, bill-generator `{"kind":"bill-generator"}`, expense-report `{"kind":"expense-report"}`, packing-slip `{"kind":"packing-slip"}`, invoice-hours `{"kind":"invoice-hours"}`, purchase-order `{"kind":"purchase-order"}`, proforma-invoice `{"kind":"proforma-invoice"}`, credit-note `{"kind":"credit-note"}` |
| `json-studio` | text-data-dev | **json-studio**, json-formatter `{"view":"raw"}`, json-validator `{"view":"validate"}`, json-viewer `{"view":"tree"}`, json-schema `{"view":"schema"}`, json-diff `{"view":"diff"}`, yaml-json `{"view":"yaml"}`, json-minifier `{"view":"minify"}`, json-sort-keys `{"view":"sort"}`, json-flatten `{"view":"flatten"}`, json-unflatten `{"view":"unflatten"}`, json-escape `{"view":"escape"}`, json-unescape `{"view":"unescape"}`, json-path `{"view":"path"}`, json-to-typescript `{"view":"typescript"}` |
| `jwt-decoder` | pdf-files-security | **jwt-decoder**, jwt-generator `{"mode":"generator"}`, jwt-inspect `{"mode":"inspect"}` |
| `key-pair-generator` | pdf-files-security | **key-pair-generator**, ssh-key-generator `{"kind":"ssh"}`, rsa-key-generator `{"kind":"rsa"}` |
| `lorem-ipsum` | text-data-dev | **lorem-ipsum** |
| `markdown-editor` | text-data-dev | **markdown-editor**, markdown-preview `{"mode":"markdown-preview"}`, markdown-to-html `{"mode":"markdown-to-html"}`, html-to-markdown `{"mode":"html-to-markdown"}`, markdown-toc `{"mode":"markdown-toc"}`, markdown-formatter `{"mode":"markdown-formatter"}` |
| `meme-generator` | images-design | **meme-generator**, add-caption `{"mode":"caption"}` |
| `mock-data-generator` | text-data-dev | **mock-data-generator**, mock-csv `{"format":"csv"}`, mock-json `{"format":"json"}` |
| `password-generator` | pdf-files-security | random-string `{"mode":"string"}`, secret-generator `{"mode":"secret"}`, **password-generator**, passphrase-generator `{"mode":"passphrase"}`, random-hex `{"mode":"hex"}`, random-base64 `{"mode":"base64"}`, pin-generator `{"mode":"pin"}` |
| `pdf-annotate` | pdf-files-security | **pdf-annotate**, pdf-sign `{"mode":"sign"}`, pdf-watermark `{"mode":"watermark"}`, pdf-page-numbers `{"mode":"page-numbers"}`, pdf-header-footer `{"mode":"header-footer"}`, pdf-add-date `{"mode":"add-date"}`, pdf-bates `{"mode":"bates"}` |
| `pdf-compare` | pdf-files-security | **pdf-compare** |
| `pdf-compress` | pdf-files-security | **pdf-compress** |
| `pdf-inspector` | pdf-files-security | **pdf-inspector**, pdf-remove-metadata `{"mode":"remove-metadata"}`, pdf-size-analyzer `{"mode":"size-analyzer"}`, pdf-structure `{"mode":"structure"}`, pdf-page-counter `{"mode":"page-counter"}`, pdf-page-dimensions `{"mode":"page-dimensions"}`, pdf-version `{"mode":"version"}`, pdf-fonts `{"mode":"fonts"}`, pdf-attachments `{"mode":"attachments"}`, pdf-color-space `{"mode":"color-space"}` |
| `pdf-merge` | pdf-files-security | **pdf-merge**, pdf-n-up `{"mode":"n-up"}`, pdf-booklet `{"mode":"booklet"}`, pdf-interleave `{"mode":"interleave"}` |
| `pdf-presentation` | pdf-files-security | **pdf-presentation** |
| `pdf-redact` | pdf-files-security | **pdf-redact** |
| `pdf-split` | pdf-files-security | **pdf-split**, pdf-extract `{"mode":"extract"}`, pdf-delete-pages `{"mode":"delete-pages"}`, pdf-reorder `{"mode":"reorder"}`, pdf-rotate `{"mode":"rotate"}`, pdf-duplicate `{"mode":"duplicate"}`, pdf-reverse `{"mode":"reverse"}`, pdf-delete-blank `{"mode":"delete-blank"}`, pdf-extract-odd-even `{"mode":"extract-odd-even"}`, pdf-crop `{"mode":"crop"}`, pdf-resize `{"mode":"resize"}`, pdf-margins `{"mode":"margins"}` |
| `pdf-studio` | pdf-files-security | **pdf-studio**, pdf-editor `{"mode":"editor"}`, pdf-viewer `{"mode":"viewer"}`, pdf-organizer `{"mode":"organizer"}`, pdf-flatten `{"mode":"flatten"}` |
| `pdf-to-images` | pdf-files-security | **pdf-to-images**, pdf-images `{"format":"images"}`, pdf-screenshot `{"format":"pdf-screenshot"}`, pdf-to-webp `{"format":"webp"}`, pdf-to-jpg `{"format":"jpg"}`, pdf-to-png `{"format":"png"}` |
| `pdf-to-text` | pdf-files-security | **pdf-to-text**, pdf-word-counter `{"mode":"word-counter"}`, pdf-to-html `{"mode":"to-html"}` |
| `pdf-unlock` | pdf-files-security | **pdf-unlock**, pdf-protect `{"mode":"protect"}`, pdf-change-password `{"mode":"change-password"}`, pdf-restrict `{"mode":"restrict"}` |
| `photo-editor` | images-design | **photo-editor** |
| `pixelate-image` | images-design | image-pixelate `{"scope":"selection"}`, pixel-art-maker `{"scope":"full"}` |
| `placeholder-image` | images-design | **placeholder-image** |
| `px-to-rem` | images-design | clamp-generator `{"mode":"clamp-generator"}`, **px-to-rem**, viewport-calculator `{"mode":"viewport-calculator"}`, grid-calculator `{"mode":"grid-calculator"}`, golden-ratio `{"mode":"golden-ratio"}`, number-base-converter `{"mode":"number-base-converter"}`, aspect-ratio `{"mode":"aspect-ratio"}`, dpi-calculator `{"mode":"dpi-calculator"}`, resolution-calculator `{"mode":"resolution-calculator"}` |
| `qr-generator` | media-utils-business-social | **qr-generator**, wifi-qr `{"kind":"wifi-qr"}`, vcard-qr `{"kind":"vcard-qr"}`, qr-scanner `{"kind":"qr-scanner"}` |
| `random-number` | media-utils-business-social | **random-number**, random-color `{"mode":"random-color"}`, random-name `{"mode":"random-name"}`, random-picker `{"mode":"random-picker"}`, dice-roller `{"mode":"dice-roller"}` |
| `regex-tester` | text-data-dev | **regex-tester**, regex-library `{"mode":"regex-library"}`, regex-escape `{"mode":"regex-escape"}`, regex-splitter `{"mode":"regex-splitter"}`, regex-match-extractor `{"mode":"regex-match-extractor"}` |
| `remove-background` | images-design | **remove-background**, remove-white-background `{"mode":"white"}`, signature-extractor `{"mode":"signature"}`, green-screen-remover `{"mode":"green"}` |
| `remove-metadata` | images-design | **remove-metadata** |
| `scientific-calculator` | media-utils-business-social | **scientific-calculator**, prime-checker `{"mode":"prime-checker"}`, gcd-lcm `{"mode":"gcd-lcm"}`, factorial-calculator `{"mode":"factorial-calculator"}`, exponent-calculator `{"mode":"exponent-calculator"}`, logarithm-calculator `{"mode":"logarithm-calculator"}`, modulo-calculator `{"mode":"modulo-calculator"}`, quadratic-solver `{"mode":"quadratic-solver"}`, fraction-calculator `{"mode":"fraction-calculator"}`, roman-numerals `{"mode":"roman-numerals"}`, number-to-words `{"mode":"number-to-words"}`, amount-in-words `{"mode":"amount-in-words"}` |
| `screen-recorder` | media-utils-business-social | **screen-recorder**, webcam-recorder `{"mode":"webcam-recorder"}`, voice-recorder `{"mode":"voice-recorder"}` |
| `screenshot-studio` | images-design | **screenshot-studio** |
| `social-image-maker` | media-utils-business-social | **social-image-maker**, social-image-resizer `{"platform":"social-image-resizer"}`, instagram-post-image `{"platform":"instagram-post-image"}`, instagram-story-image `{"platform":"instagram-story-image"}`, x-post-image `{"platform":"x-post-image"}`, x-header-image `{"platform":"x-header-image"}`, linkedin-post-image `{"platform":"linkedin-post-image"}`, linkedin-banner-image `{"platform":"linkedin-banner-image"}`, youtube-thumbnail-image `{"platform":"youtube-thumbnail-image"}`, youtube-banner-image `{"platform":"youtube-banner-image"}`, profile-picture-maker `{"platform":"profile-picture-maker"}` |
| `sprite-sheet-generator` | images-design | **sprite-sheet-generator** |
| `sql-formatter` | text-data-dev | **sql-formatter**, sql-minifier `{"mode":"sql-minifier"}`, sql-insert-generator `{"mode":"sql-insert-generator"}`, sql-in-clause `{"mode":"sql-in-clause"}` |
| `statistics-calculator` | text-data-dev | **statistics-calculator**, standard-deviation `{"mode":"standard-deviation"}`, percentile-calculator `{"mode":"percentile-calculator"}`, average-calculator `{"mode":"average-calculator"}`, weighted-average `{"mode":"weighted-average"}` |
| `stopwatch` | media-utils-business-social | **stopwatch**, timer `{"mode":"timer"}`, pomodoro-timer `{"mode":"pomodoro"}` |
| `subnet-calculator` | text-data-dev | **subnet-calculator**, cidr-splitter `{"mode":"cidr-splitter"}`, ip-range-to-cidr `{"mode":"ip-range-to-cidr"}`, ipv6-calculator `{"mode":"ipv6-calculator"}`, ip-converter `{"mode":"ip-converter"}`, chmod-calculator `{"mode":"chmod-calculator"}` |
| `svg-tools` | images-design | svg-to-png `{"mode":"rasterize"}`, **svg-tools**, svg-optimizer `{"mode":"optimize"}`, svg-inspector `{"mode":"inspect"}` |
| `text-analyzer` | text-data-dev | word-counter `{"focus":"words"}`, **text-analyzer**, character-counter `{"focus":"characters"}`, reading-time `{"focus":"reading"}`, duplicate-word-finder `{"focus":"duplicates"}`, repeated-phrase-finder `{"focus":"phrases"}`, sentence-counter `{"focus":"sentences"}`, paragraph-counter `{"focus":"paragraphs"}`, line-counter `{"focus":"lines"}`, social-character-counter `{"focus":"social"}` |
| `text-cleaner` | text-data-dev | **text-cleaner**, remove-duplicate-lines `{"op":"remove-duplicate-lines"}`, sort-lines `{"op":"sort-lines"}`, reverse-lines `{"op":"reverse-lines"}`, remove-empty-lines `{"op":"remove-empty-lines"}`, line-numbers `{"op":"line-numbers"}`, shuffle-lines `{"op":"shuffle-lines"}`, trim-whitespace `{"op":"trim-whitespace"}`, remove-extra-spaces `{"op":"remove-extra-spaces"}` |
| `text-redactor` | pdf-files-security | **text-redactor** |
| `text-to-pdf` | pdf-files-security | **text-to-pdf**, markdown-to-pdf `{"source":"markdown"}`, docx-to-pdf `{"source":"docx"}`, pptx-to-pdf `{"source":"pptx"}`, html-to-pdf `{"source":"html"}` |
| `time-calculator` | media-utils-business-social | **time-calculator**, date-difference `{"mode":"date-difference"}`, world-clock `{"mode":"world-clock"}`, week-number `{"mode":"week-number"}`, iso-8601-formatter `{"mode":"iso-8601-formatter"}`, relative-time `{"mode":"relative-time"}`, countdown-timer `{"mode":"countdown-timer"}`, duration-calculator `{"mode":"duration-calculator"}`, working-days `{"mode":"working-days"}`, add-days `{"mode":"add-days"}` |
| `timestamp-converter` | text-data-dev | **timestamp-converter**, unix-timestamp `{"mode":"unix-timestamp"}` |
| `timezone-converter` | text-data-dev | **timezone-converter** |
| `tone-generator` | media-utils-business-social | **tone-generator**, noise-generator `{"mode":"noise-generator"}`, metronome `{"mode":"metronome"}`, frequency-sweep `{"mode":"frequency-sweep"}`, binaural-beats `{"mode":"binaural-beats"}`, dtmf-generator `{"mode":"dtmf-generator"}` |
| `totp-generator` | pdf-files-security | **totp-generator** |
| `unit-converter` | media-utils-business-social | **unit-converter**, length-converter `{"kind":"length-converter"}`, weight-converter `{"kind":"weight-converter"}`, temperature-converter `{"kind":"temperature-converter"}`, speed-converter `{"kind":"speed-converter"}`, area-converter `{"kind":"area-converter"}`, volume-converter `{"kind":"volume-converter"}`, bytes-converter `{"kind":"bytes-converter"}` |
| `url-parser` | text-data-dev | url-cleaner `{"mode":"url-cleaner"}`, url-encoder `{"mode":"url-encoder"}`, url-decoder `{"mode":"url-decoder"}`, **url-parser**, utm-cleaner `{"mode":"utm-cleaner"}`, query-string-builder `{"mode":"query-string-builder"}`, query-string-parser `{"mode":"query-string-parser"}`, utm-builder `{"mode":"utm-builder"}` |
| `user-agent` | text-data-dev | **user-agent**, browser-info `{"mode":"browser-info"}`, keyboard-tester `{"mode":"keyboard-tester"}` |
| `uuid-generator` | pdf-files-security | **uuid-generator**, nanoid-generator `{"kind":"nanoid"}` |
| `video-inspector` | media-utils-business-social | video-frames `{"op":"video-frames"}`, video-trim `{"op":"video-trim"}`, **video-inspector**, video-thumbnails `{"op":"video-thumbnails"}`, extract-audio `{"op":"extract-audio"}`, video-crop `{"op":"video-crop"}`, video-compress `{"op":"video-compress"}`, video-resize `{"op":"video-resize"}`, mute-video `{"op":"mute-video"}`, video-rotate `{"op":"video-rotate"}`, video-speed `{"op":"video-speed"}`, video-converter `{"op":"video-converter"}` |
| `webcam-photo` | images-design | **webcam-photo** |
| `xml-formatter` | text-data-dev | **xml-formatter**, xml-validator `{"mode":"xml-validator"}` |
| `yaml-formatter` | text-data-dev | **yaml-formatter** |
| `zip-tool` | pdf-files-security | **zip-tool**, zip-create `{"tab":"create"}`, zip-browser `{"tab":"browse"}` |

## Do-not-create list (cross-category aliases)

- `image-optimizer` → `image-compress` (images-design); preset {"format":"webp","optimize":true}
- `batch-resize` → `image-resize` (images-design); preset {"batch":true}
- `batch-convert` → `image-convert` (images-design); preset {"batch":true}
- `batch-compress` → `image-compress` (images-design); preset {"batch":true}
- `image-pixelate` → `pixelate-image` (images-design); preset {"scope":"selection"}
- `color-extractor` → `image-palette` (images-design); preset {"mode":"colors"}
- `image-filters` → `image-effects` (images-design); preset {"effect":"image-filters"}
- `grayscale-image` → `image-effects` (images-design); preset {"effect":"grayscale-image"}
- `sepia-filter` → `image-effects` (images-design); preset {"effect":"sepia-filter"}
- `invert-image` → `image-effects` (images-design); preset {"effect":"invert-image"}
- `duotone-generator` → `image-effects` (images-design); preset {"effect":"duotone-generator"}
- `posterize-image` → `image-effects` (images-design); preset {"effect":"posterize-image"}
- `threshold-image` → `image-effects` (images-design); preset {"effect":"threshold-image"}
- `emboss-image` → `image-effects` (images-design); preset {"effect":"emboss-image"}
- `edge-detection` → `image-effects` (images-design); preset {"effect":"edge-detection"}
- `photo-to-sketch` → `image-effects` (images-design); preset {"effect":"photo-to-sketch"}
- `halftone-generator` → `image-effects` (images-design); preset {"effect":"halftone-generator"}
- `pixel-art-maker` → `pixelate-image` (images-design); preset {"scope":"full"}
- `colorize-image` → `image-effects` (images-design); preset {"effect":"colorize-image"}
- `vignette-effect` → `image-effects` (images-design); preset {"effect":"vignette-effect"}
- `film-grain` → `image-effects` (images-design); preset {"effect":"film-grain"}
- `blur-image` → `image-effects` (images-design); preset {"effect":"blur-image"}
- `sharpen-image` → `image-effects` (images-design); preset {"effect":"sharpen-image"}
- `gamma-correction` → `image-effects` (images-design); preset {"effect":"gamma-correction"}
- `hue-shift` → `image-effects` (images-design); preset {"effect":"hue-shift"}
- `solarize-image` → `image-effects` (images-design); preset {"effect":"solarize-image"}
- `image-transform` → `image-rotate` (images-design); preset {"mode":"transform","batch":true}
- `image-flip` → `image-rotate` (images-design); preset {"mode":"flip","batch":false}
- `batch-rotate` → `image-rotate` (images-design); preset {"mode":"batch-rotate","batch":true}
- `batch-crop` → `image-crop` (images-design); preset {"batch":true}
- `rounded-corners` → `image-border` (images-design); preset {"shape":"rounded"}
- `circle-crop` → `image-border` (images-design); preset {"shape":"circle"}
- `screenshot-stitch-vertical` → `image-combine` (images-design); preset {"axis":"vertical"}
- `screenshot-stitch-horizontal` → `image-combine` (images-design); preset {"axis":"horizontal"}
- `macos-window-frame` → `browser-mockup` (images-design); preset {"frame":"macos-window-frame"}
- `windows-window-frame` → `browser-mockup` (images-design); preset {"frame":"windows-window-frame"}
- `phone-mockup` → `browser-mockup` (images-design); preset {"frame":"phone-mockup"}
- `laptop-mockup` → `browser-mockup` (images-design); preset {"frame":"laptop-mockup"}
- `jpg-to-png` → `image-convert` (images-design); preset {"from":"jpg","to":"png"}
- `png-to-jpg` → `image-convert` (images-design); preset {"from":"png","to":"jpg"}
- `jpg-to-webp` → `image-convert` (images-design); preset {"from":"jpg","to":"webp"}
- `png-to-webp` → `image-convert` (images-design); preset {"from":"png","to":"webp"}
- `webp-to-jpg` → `image-convert` (images-design); preset {"from":"webp","to":"jpg"}
- `webp-to-png` → `image-convert` (images-design); preset {"from":"webp","to":"png"}
- `avif-to-jpg` → `image-convert` (images-design); preset {"from":"avif","to":"jpg"}
- `avif-to-png` → `image-convert` (images-design); preset {"from":"avif","to":"png"}
- `bmp-to-png` → `image-convert` (images-design); preset {"from":"bmp","to":"png"}
- `gif-to-png` → `image-convert` (images-design); preset {"from":"gif","to":"png"}
- `text-favicon` → `favicon-generator` (images-design); preset {"source":"text"}
- `image-to-ico` → `favicon-generator` (images-design); preset {"source":"file"}
- `app-icon-generator` → `favicon-generator` (images-design); preset {"source":"app"}
- `remove-white-background` → `remove-background` (images-design); preset {"mode":"white"}
- `signature-extractor` → `remove-background` (images-design); preset {"mode":"signature"}
- `green-screen-remover` → `remove-background` (images-design); preset {"mode":"green"}
- `add-caption` → `meme-generator` (images-design); preset {"mode":"caption"}
- `add-text-to-image` → `image-watermark` (images-design); preset {"mode":"text"}
- `pdf-images` → `pdf-to-images` (pdf-files-security); preset {"format":"images"}
- `svg-to-png` → `svg-tools` (images-design); preset {"mode":"rasterize"}
- `color-blindness-simulator` → `image-color-blindness` (images-design); preset {"mode":"palette"}
- `mesh-gradient-generator` → `background-generator` (images-design); preset {"mode":"mesh-gradient-generator"}
- `pattern-generator` → `background-generator` (images-design); preset {"mode":"pattern-generator"}
- `noise-texture-generator` → `background-generator` (images-design); preset {"mode":"noise-texture-generator"}
- `css-pattern-generator` → `background-generator` (images-design); preset {"mode":"css-pattern-generator"}
- `gif-frames` → `gif-maker` (images-design); preset {"source":"frames"}
- `pdf-editor` → `pdf-studio` (pdf-files-security); preset {"mode":"editor"}
- `pdf-viewer` → `pdf-studio` (pdf-files-security); preset {"mode":"viewer"}
- `pdf-extract` → `pdf-split` (pdf-files-security); preset {"mode":"extract"}
- `pdf-delete-pages` → `pdf-split` (pdf-files-security); preset {"mode":"delete-pages"}
- `pdf-reorder` → `pdf-split` (pdf-files-security); preset {"mode":"reorder"}
- `pdf-rotate` → `pdf-split` (pdf-files-security); preset {"mode":"rotate"}
- `pdf-duplicate` → `pdf-split` (pdf-files-security); preset {"mode":"duplicate"}
- `pdf-reverse` → `pdf-split` (pdf-files-security); preset {"mode":"reverse"}
- `pdf-organizer` → `pdf-studio` (pdf-files-security); preset {"mode":"organizer"}
- `pdf-sign` → `pdf-annotate` (pdf-files-security); preset {"mode":"sign"}
- `pdf-remove-metadata` → `pdf-inspector` (pdf-files-security); preset {"mode":"remove-metadata"}
- `pdf-size-analyzer` → `pdf-inspector` (pdf-files-security); preset {"mode":"size-analyzer"}
- `pdf-watermark` → `pdf-annotate` (pdf-files-security); preset {"mode":"watermark"}
- `pdf-page-numbers` → `pdf-annotate` (pdf-files-security); preset {"mode":"page-numbers"}
- `pdf-screenshot` → `pdf-to-images` (pdf-files-security); preset {"format":"pdf-screenshot"}
- `pdf-delete-blank` → `pdf-split` (pdf-files-security); preset {"mode":"delete-blank"}
- `pdf-header-footer` → `pdf-annotate` (pdf-files-security); preset {"mode":"header-footer"}
- `pdf-add-date` → `pdf-annotate` (pdf-files-security); preset {"mode":"add-date"}
- `pdf-bates` → `pdf-annotate` (pdf-files-security); preset {"mode":"bates"}
- `pdf-flatten` → `pdf-studio` (pdf-files-security); preset {"mode":"flatten"}
- `pdf-structure` → `pdf-inspector` (pdf-files-security); preset {"mode":"structure"}
- `pdf-page-counter` → `pdf-inspector` (pdf-files-security); preset {"mode":"page-counter"}
- `pdf-page-dimensions` → `pdf-inspector` (pdf-files-security); preset {"mode":"page-dimensions"}
- `pdf-version` → `pdf-inspector` (pdf-files-security); preset {"mode":"version"}
- `pdf-fonts` → `pdf-inspector` (pdf-files-security); preset {"mode":"fonts"}
- `pdf-attachments` → `pdf-inspector` (pdf-files-security); preset {"mode":"attachments"}
- `pdf-color-space` → `pdf-inspector` (pdf-files-security); preset {"mode":"color-space"}
- `markdown-to-pdf` → `text-to-pdf` (pdf-files-security); preset {"source":"markdown"}
- `docx-to-pdf` → `text-to-pdf` (pdf-files-security); preset {"source":"docx"}
- `pptx-to-pdf` → `text-to-pdf` (pdf-files-security); preset {"source":"pptx"}
- `html-to-pdf` → `text-to-pdf` (pdf-files-security); preset {"source":"html"}
- `pdf-word-counter` → `pdf-to-text` (pdf-files-security); preset {"mode":"word-counter"}
- `pdf-to-html` → `pdf-to-text` (pdf-files-security); preset {"mode":"to-html"}
- `pdf-to-webp` → `pdf-to-images` (pdf-files-security); preset {"format":"webp"}
- `pdf-to-jpg` → `pdf-to-images` (pdf-files-security); preset {"format":"jpg"}
- `pdf-to-png` → `pdf-to-images` (pdf-files-security); preset {"format":"png"}
- `pdf-extract-odd-even` → `pdf-split` (pdf-files-security); preset {"mode":"extract-odd-even"}
- `pdf-protect` → `pdf-unlock` (pdf-files-security); preset {"mode":"protect"}
- `pdf-change-password` → `pdf-unlock` (pdf-files-security); preset {"mode":"change-password"}
- `pdf-restrict` → `pdf-unlock` (pdf-files-security); preset {"mode":"restrict"}
- `pdf-n-up` → `pdf-merge` (pdf-files-security); preset {"mode":"n-up"}
- `pdf-booklet` → `pdf-merge` (pdf-files-security); preset {"mode":"booklet"}
- `pdf-crop` → `pdf-split` (pdf-files-security); preset {"mode":"crop"}
- `pdf-resize` → `pdf-split` (pdf-files-security); preset {"mode":"resize"}
- `pdf-margins` → `pdf-split` (pdf-files-security); preset {"mode":"margins"}
- `pdf-interleave` → `pdf-merge` (pdf-files-security); preset {"mode":"interleave"}
- `json-formatter` → `json-studio` (text-data-dev); preset {"view":"raw"}
- `csv-analyzer` → `csv-studio` (text-data-dev); preset {"view":"columns"}
- `csv-cleaner` → `csv-studio` (text-data-dev); preset {"view":"clean"}
- `csv-chart` → `csv-studio` (text-data-dev); preset {"view":"chart"}
- `csv-duplicates` → `csv-studio` (text-data-dev); preset {"view":"duplicates"}
- `csv-missing` → `csv-studio` (text-data-dev); preset {"view":"missing"}
- `csv-split-column` → `csv-studio` (text-data-dev); preset {"view":"split"}
- `csv-merge-columns` → `csv-studio` (text-data-dev); preset {"view":"merge"}
- `csv-sort-filter` → `csv-studio` (text-data-dev); preset {"view":"sort"}
- `csv-to-json` → `csv-studio` (text-data-dev); preset {"view":"json"}
- `json-to-csv` → `csv-studio` (text-data-dev); preset {"view":"from-json"}
- `json-validator` → `json-studio` (text-data-dev); preset {"view":"validate"}
- `json-viewer` → `json-studio` (text-data-dev); preset {"view":"tree"}
- `json-schema` → `json-studio` (text-data-dev); preset {"view":"schema"}
- `json-diff` → `json-studio` (text-data-dev); preset {"view":"diff"}
- `tsv-to-csv` → `csv-studio` (text-data-dev); preset {"view":"from-tsv"}
- `csv-to-tsv` → `csv-studio` (text-data-dev); preset {"view":"tsv"}
- `csv-delimiter-converter` → `csv-studio` (text-data-dev); preset {"view":"delimiter"}
- `csv-validator` → `csv-studio` (text-data-dev); preset {"view":"validate"}
- `csv-formatter` → `csv-studio` (text-data-dev); preset {"view":"format"}
- `standard-deviation` → `statistics-calculator` (text-data-dev); preset {"mode":"standard-deviation"}
- `percentile-calculator` → `statistics-calculator` (text-data-dev); preset {"mode":"percentile-calculator"}
- `yaml-json` → `json-studio` (text-data-dev); preset {"view":"yaml"}
- `json-minifier` → `json-studio` (text-data-dev); preset {"view":"minify"}
- `json-sort-keys` → `json-studio` (text-data-dev); preset {"view":"sort"}
- `json-flatten` → `json-studio` (text-data-dev); preset {"view":"flatten"}
- `json-unflatten` → `json-studio` (text-data-dev); preset {"view":"unflatten"}
- `json-escape` → `json-studio` (text-data-dev); preset {"view":"escape"}
- `json-unescape` → `json-studio` (text-data-dev); preset {"view":"unescape"}
- `json-path` → `json-studio` (text-data-dev); preset {"view":"path"}
- `json-to-typescript` → `json-studio` (text-data-dev); preset {"view":"typescript"}
- `csv-to-sql` → `csv-studio` (text-data-dev); preset {"view":"sql"}
- `json-to-sql` → `csv-studio` (text-data-dev); preset {"view":"sql"}
- `mock-csv` → `mock-data-generator` (text-data-dev); preset {"format":"csv"}
- `url-cleaner` → `url-parser` (text-data-dev); preset {"mode":"url-cleaner"}
- `regex-library` → `regex-tester` (text-data-dev); preset {"mode":"regex-library"}
- `base64-decode` → `base64` (text-data-dev); preset {"mode":"decode"}
- `url-encoder` → `url-parser` (text-data-dev); preset {"mode":"url-encoder"}
- `url-decoder` → `url-parser` (text-data-dev); preset {"mode":"url-decoder"}
- `html-decode` → `html-entities` (text-data-dev); preset {"mode":"html-decode"}
- `nanoid-generator` → `uuid-generator` (pdf-files-security); preset {"kind":"nanoid"}
- `sql-minifier` → `sql-formatter` (text-data-dev); preset {"mode":"sql-minifier"}
- `xml-validator` → `xml-formatter` (text-data-dev); preset {"mode":"xml-validator"}
- `mime-lookup` → `http-status` (text-data-dev); preset {"kind":"mime-lookup"}
- `browser-info` → `user-agent` (text-data-dev); preset {"mode":"browser-info"}
- `keyboard-tester` → `user-agent` (text-data-dev); preset {"mode":"keyboard-tester"}
- `hex-decoder` → `hex-encoder` (text-data-dev); preset {"mode":"hex-decoder"}
- `binary-converter` → `hex-encoder` (text-data-dev); preset {"mode":"binary-converter"}
- `ascii-converter` → `hex-encoder` (text-data-dev); preset {"mode":"ascii-converter"}
- `octal-converter` → `hex-encoder` (text-data-dev); preset {"mode":"octal-converter"}
- `unicode-converter` → `hex-encoder` (text-data-dev); preset {"mode":"unicode-converter"}
- `code-point-converter` → `hex-encoder` (text-data-dev); preset {"mode":"code-point-converter"}
- `base32-encoder` → `hex-encoder` (text-data-dev); preset {"mode":"base32-encoder"}
- `rot13` → `hex-encoder` (text-data-dev); preset {"mode":"rot13"}
- `morse-code` → `hex-encoder` (text-data-dev); preset {"mode":"morse-code"}
- `unicode-inspector` → `hex-encoder` (text-data-dev); preset {"mode":"unicode-inspector"}
- `utm-cleaner` → `url-parser` (text-data-dev); preset {"mode":"utm-cleaner"}
- `query-string-builder` → `url-parser` (text-data-dev); preset {"mode":"query-string-builder"}
- `query-string-parser` → `url-parser` (text-data-dev); preset {"mode":"query-string-parser"}
- `utm-builder` → `url-parser` (text-data-dev); preset {"mode":"utm-builder"}
- `curl-converter` → `http-client` (text-data-dev); preset {"target":"curl-converter"}
- `curl-generator` → `http-client` (text-data-dev); preset {"target":"curl-generator"}
- `fetch-generator` → `http-client` (text-data-dev); preset {"target":"fetch-generator"}
- `axios-generator` → `http-client` (text-data-dev); preset {"target":"axios-generator"}
- `httpie-generator` → `http-client` (text-data-dev); preset {"target":"httpie-generator"}
- `http-headers-reference` → `http-status` (text-data-dev); preset {"kind":"http-headers-reference"}
- `git-commands` → `http-status` (text-data-dev); preset {"kind":"git-commands"}
- `ascii-table` → `hex-encoder` (text-data-dev); preset {"mode":"ascii-table"}
- `conventional-commit` → `gitignore-generator` (text-data-dev); preset {"mode":"conventional-commit"}
- `git-branch-name` → `gitignore-generator` (text-data-dev); preset {"mode":"git-branch-name"}
- `semver-calculator` → `http-status` (text-data-dev); preset {"kind":"semver-calculator"}
- `semver-parser` → `http-status` (text-data-dev); preset {"kind":"semver-parser"}
- `github-url-parser` → `http-status` (text-data-dev); preset {"kind":"github-url-parser"}
- `sql-insert-generator` → `sql-formatter` (text-data-dev); preset {"mode":"sql-insert-generator"}
- `sql-in-clause` → `sql-formatter` (text-data-dev); preset {"mode":"sql-in-clause"}
- `mock-json` → `mock-data-generator` (text-data-dev); preset {"format":"json"}
- `html-minifier` → `html-formatter` (text-data-dev); preset {"language":"html","mode":"minify"}
- `css-formatter` → `html-formatter` (text-data-dev); preset {"language":"css","mode":"format"}
- `css-minifier` → `html-formatter` (text-data-dev); preset {"language":"css","mode":"minify"}
- `css-playground` → `html-playground` (text-data-dev); preset {"language":"css"}
- `javascript-playground` → `html-playground` (text-data-dev); preset {"language":"javascript"}
- `regex-escape` → `regex-tester` (text-data-dev); preset {"mode":"regex-escape"}
- `regex-splitter` → `regex-tester` (text-data-dev); preset {"mode":"regex-splitter"}
- `regex-match-extractor` → `regex-tester` (text-data-dev); preset {"mode":"regex-match-extractor"}
- `jwt-generator` → `jwt-decoder` (pdf-files-security); preset {"mode":"generator"}
- `cidr-splitter` → `subnet-calculator` (text-data-dev); preset {"mode":"cidr-splitter"}
- `ip-range-to-cidr` → `subnet-calculator` (text-data-dev); preset {"mode":"ip-range-to-cidr"}
- `ipv6-calculator` → `subnet-calculator` (text-data-dev); preset {"mode":"ipv6-calculator"}
- `ip-converter` → `subnet-calculator` (text-data-dev); preset {"mode":"ip-converter"}
- `chmod-calculator` → `subnet-calculator` (text-data-dev); preset {"mode":"chmod-calculator"}
- `unix-timestamp` → `timestamp-converter` (text-data-dev); preset {"mode":"unix-timestamp"}
- `camel-case` → `case-converter` (text-data-dev); preset {"case":"camel"}
- `pascal-case` → `case-converter` (text-data-dev); preset {"case":"pascal"}
- `snake-case` → `case-converter` (text-data-dev); preset {"case":"snake"}
- `kebab-case` → `case-converter` (text-data-dev); preset {"case":"kebab"}
- `slug-generator` → `case-converter` (text-data-dev); preset {"case":"slug"}
- `whitespace-visualizer` → `hex-encoder` (text-data-dev); preset {"mode":"whitespace-visualizer"}
- `constant-case` → `case-converter` (text-data-dev); preset {"case":"constant"}
- `dot-case` → `case-converter` (text-data-dev); preset {"case":"dot"}
- `path-case` → `case-converter` (text-data-dev); preset {"case":"path"}
- `lowercase` → `case-converter` (text-data-dev); preset {"case":"lower"}
- `uppercase` → `case-converter` (text-data-dev); preset {"case":"upper"}
- `title-case` → `case-converter` (text-data-dev); preset {"case":"title"}
- `sentence-case` → `case-converter` (text-data-dev); preset {"case":"sentence"}
- `clamp-generator` → `px-to-rem` (images-design); preset {"mode":"clamp-generator"}
- `hex-viewer` → `file-inspector` (pdf-files-security); preset {"mode":"hex-viewer"}
- `viewport-calculator` → `px-to-rem` (images-design); preset {"mode":"viewport-calculator"}
- `grid-calculator` → `px-to-rem` (images-design); preset {"mode":"grid-calculator"}
- `golden-ratio` → `px-to-rem` (images-design); preset {"mode":"golden-ratio"}
- `number-base-converter` → `px-to-rem` (images-design); preset {"mode":"number-base-converter"}
- `random-string` → `password-generator` (pdf-files-security); preset {"mode":"string"}
- `secret-generator` → `password-generator` (pdf-files-security); preset {"mode":"secret"}
- `file-hash` → `hash-generator` (pdf-files-security); preset {"source":"file"}
- `ssh-key-generator` → `key-pair-generator` (pdf-files-security); preset {"kind":"ssh"}
- `rsa-key-generator` → `key-pair-generator` (pdf-files-security); preset {"kind":"rsa"}
- `og-image-maker` → `code-to-image` (images-design); preset {"source":"og"}
- `word-counter` → `text-analyzer` (text-data-dev); preset {"focus":"words"}
- `markdown-preview` → `markdown-editor` (text-data-dev); preset {"mode":"markdown-preview"}
- `character-counter` → `text-analyzer` (text-data-dev); preset {"focus":"characters"}
- `reading-time` → `text-analyzer` (text-data-dev); preset {"focus":"reading"}
- `remove-duplicate-lines` → `text-cleaner` (text-data-dev); preset {"op":"remove-duplicate-lines"}
- `sort-lines` → `text-cleaner` (text-data-dev); preset {"op":"sort-lines"}
- `reverse-lines` → `text-cleaner` (text-data-dev); preset {"op":"reverse-lines"}
- `remove-empty-lines` → `text-cleaner` (text-data-dev); preset {"op":"remove-empty-lines"}
- `extract-emails` → `extract-urls` (text-data-dev); preset {"kind":"extract-emails"}
- `extract-hashtags` → `extract-urls` (text-data-dev); preset {"kind":"extract-hashtags"}
- `extract-mentions` → `extract-urls` (text-data-dev); preset {"kind":"extract-mentions"}
- `text-diff` → `diff-checker` (text-data-dev); preset {"mode":"text-diff"}
- `line-numbers` → `text-cleaner` (text-data-dev); preset {"op":"line-numbers"}
- `markdown-to-html` → `markdown-editor` (text-data-dev); preset {"mode":"markdown-to-html"}
- `html-to-markdown` → `markdown-editor` (text-data-dev); preset {"mode":"html-to-markdown"}
- `markdown-toc` → `markdown-editor` (text-data-dev); preset {"mode":"markdown-toc"}
- `markdown-link-extractor` → `extract-urls` (text-data-dev); preset {"kind":"markdown-link-extractor"}
- `markdown-formatter` → `markdown-editor` (text-data-dev); preset {"mode":"markdown-formatter"}
- `duplicate-word-finder` → `text-analyzer` (text-data-dev); preset {"focus":"duplicates"}
- `repeated-phrase-finder` → `text-analyzer` (text-data-dev); preset {"focus":"phrases"}
- `shuffle-lines` → `text-cleaner` (text-data-dev); preset {"op":"shuffle-lines"}
- `trim-whitespace` → `text-cleaner` (text-data-dev); preset {"op":"trim-whitespace"}
- `remove-extra-spaces` → `text-cleaner` (text-data-dev); preset {"op":"remove-extra-spaces"}
- `strip-html-tags` → `html-entities` (text-data-dev); preset {"mode":"strip-html-tags"}
- `smart-quotes` → `html-entities` (text-data-dev); preset {"mode":"smart-quotes"}
- `extract-numbers` → `extract-urls` (text-data-dev); preset {"kind":"extract-numbers"}
- `extract-phone-numbers` → `extract-urls` (text-data-dev); preset {"kind":"extract-phone-numbers"}
- `sentence-counter` → `text-analyzer` (text-data-dev); preset {"focus":"sentences"}
- `paragraph-counter` → `text-analyzer` (text-data-dev); preset {"focus":"paragraphs"}
- `line-counter` → `text-analyzer` (text-data-dev); preset {"focus":"lines"}
- `markdown-diff` → `diff-checker` (text-data-dev); preset {"mode":"markdown-diff"}
- `bold-text-generator` → `fancy-text-generator` (text-data-dev); preset {"style":"bold-text-generator"}
- `italic-text-generator` → `fancy-text-generator` (text-data-dev); preset {"style":"italic-text-generator"}
- `cursive-text-generator` → `fancy-text-generator` (text-data-dev); preset {"style":"cursive-text-generator"}
- `strikethrough-text` → `fancy-text-generator` (text-data-dev); preset {"style":"strikethrough-text"}
- `upside-down-text` → `fancy-text-generator` (text-data-dev); preset {"style":"upside-down-text"}
- `small-caps-text` → `fancy-text-generator` (text-data-dev); preset {"style":"small-caps-text"}
- `bubble-text` → `fancy-text-generator` (text-data-dev); preset {"style":"bubble-text"}
- `fancy-to-plain-text` → `fancy-text-generator` (text-data-dev); preset {"style":"fancy-to-plain-text"}
- `decrypt-text` → `encrypt-text` (pdf-files-security); preset {"mode":"decrypt"}
- `gradient-generator` → `background-generator` (images-design); preset {"mode":"gradient-generator"}
- `palette-generator` → `color-tools` (images-design); preset {"mode":"palette"}
- `border-radius` → `css-shadow` (images-design); preset {"mode":"border-radius"}
- `type-scale` → `css-shadow` (images-design); preset {"mode":"type-scale"}
- `font-inspector` → `font-pairing` (images-design); preset {"mode":"preview"}
- `svg-optimizer` → `svg-tools` (images-design); preset {"mode":"optimize"}
- `svg-inspector` → `svg-tools` (images-design); preset {"mode":"inspect"}
- `spacing-calculator` → `css-shadow` (images-design); preset {"mode":"spacing-calculator"}
- `text-shadow-generator` → `css-shadow` (images-design); preset {"mode":"text-shadow-generator"}
- `glassmorphism-generator` → `css-shadow` (images-design); preset {"mode":"glassmorphism-generator"}
- `neumorphism-generator` → `css-shadow` (images-design); preset {"mode":"neumorphism-generator"}
- `neo-brutalism-generator` → `css-shadow` (images-design); preset {"mode":"neo-brutalism-generator"}
- `css-button-generator` → `css-shadow` (images-design); preset {"mode":"css-button-generator"}
- `css-blob-generator` → `css-shadow` (images-design); preset {"mode":"css-blob-generator"}
- `css-noise-generator` → `background-generator` (images-design); preset {"mode":"css-noise-generator"}
- `responsive-font-calculator` → `css-shadow` (images-design); preset {"mode":"responsive-font-calculator"}
- `aspect-ratio` → `px-to-rem` (images-design); preset {"mode":"aspect-ratio"}
- `dpi-calculator` → `px-to-rem` (images-design); preset {"mode":"dpi-calculator"}
- `zip-create` → `zip-tool` (pdf-files-security); preset {"tab":"create"}
- `file-type-detector` → `file-inspector` (pdf-files-security); preset {"mode":"file-type-detector"}
- `file-size-analyzer` → `file-inspector` (pdf-files-security); preset {"mode":"file-size-analyzer"}
- `duplicate-files` → `file-inspector` (pdf-files-security); preset {"mode":"duplicate-files"}
- `file-compare` → `file-inspector` (pdf-files-security); preset {"mode":"file-compare"}
- `folder-inspector` → `file-inspector` (pdf-files-security); preset {"mode":"folder-inspector"}
- `zip-browser` → `zip-tool` (pdf-files-security); preset {"tab":"browse"}
- `decrypt-file` → `encrypt-file` (pdf-files-security); preset {"mode":"decrypt"}
- `length-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"length-converter"}
- `weight-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"weight-converter"}
- `temperature-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"temperature-converter"}
- `speed-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"speed-converter"}
- `area-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"area-converter"}
- `volume-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"volume-converter"}
- `bytes-converter` → `unit-converter` (media-utils-business-social); preset {"kind":"bytes-converter"}
- `percentage-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"percentage-calculator"}
- `percentage-change` → `compound-interest` (media-utils-business-social); preset {"mode":"percentage-change"}
- `ratio-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"ratio-calculator"}
- `cagr-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"cagr-calculator"}
- `loan-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"loan-calculator"}
- `emi-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"emi-calculator"}
- `discount-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"discount-calculator"}
- `tip-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"tip-calculator"}
- `date-difference` → `time-calculator` (media-utils-business-social); preset {"mode":"date-difference"}
- `resolution-calculator` → `px-to-rem` (images-design); preset {"mode":"resolution-calculator"}
- `simple-interest` → `compound-interest` (media-utils-business-social); preset {"mode":"simple-interest"}
- `sip-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"sip-calculator"}
- `inflation-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"inflation-calculator"}
- `savings-goal` → `compound-interest` (media-utils-business-social); preset {"mode":"savings-goal"}
- `rule-of-72` → `compound-interest` (media-utils-business-social); preset {"mode":"rule-of-72"}
- `unit-price` → `compound-interest` (media-utils-business-social); preset {"mode":"unit-price"}
- `vat-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"vat-calculator"}
- `average-calculator` → `statistics-calculator` (text-data-dev); preset {"mode":"average-calculator"}
- `weighted-average` → `statistics-calculator` (text-data-dev); preset {"mode":"weighted-average"}
- `prime-checker` → `scientific-calculator` (media-utils-business-social); preset {"mode":"prime-checker"}
- `gcd-lcm` → `scientific-calculator` (media-utils-business-social); preset {"mode":"gcd-lcm"}
- `factorial-calculator` → `scientific-calculator` (media-utils-business-social); preset {"mode":"factorial-calculator"}
- `exponent-calculator` → `scientific-calculator` (media-utils-business-social); preset {"mode":"exponent-calculator"}
- `logarithm-calculator` → `scientific-calculator` (media-utils-business-social); preset {"mode":"logarithm-calculator"}
- `modulo-calculator` → `scientific-calculator` (media-utils-business-social); preset {"mode":"modulo-calculator"}
- `quadratic-solver` → `scientific-calculator` (media-utils-business-social); preset {"mode":"quadratic-solver"}
- `fraction-calculator` → `scientific-calculator` (media-utils-business-social); preset {"mode":"fraction-calculator"}
- `split-bill` → `compound-interest` (media-utils-business-social); preset {"mode":"split-bill"}
- `proportion-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"proportion-calculator"}
- `mortgage-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"mortgage-calculator"}
- `world-clock` → `time-calculator` (media-utils-business-social); preset {"mode":"world-clock"}
- `wifi-qr` → `qr-generator` (media-utils-business-social); preset {"kind":"wifi-qr"}
- `vcard-qr` → `qr-generator` (media-utils-business-social); preset {"kind":"vcard-qr"}
- `qr-scanner` → `qr-generator` (media-utils-business-social); preset {"kind":"qr-scanner"}
- `ean-barcode` → `barcode-generator` (media-utils-business-social); preset {"format":"ean13"}
- `upc-barcode` → `barcode-generator` (media-utils-business-social); preset {"format":"upca"}
- `week-number` → `time-calculator` (media-utils-business-social); preset {"mode":"week-number"}
- `iso-8601-formatter` → `time-calculator` (media-utils-business-social); preset {"mode":"iso-8601-formatter"}
- `relative-time` → `time-calculator` (media-utils-business-social); preset {"mode":"relative-time"}
- `countdown-timer` → `time-calculator` (media-utils-business-social); preset {"mode":"countdown-timer"}
- `duration-calculator` → `time-calculator` (media-utils-business-social); preset {"mode":"duration-calculator"}
- `working-days` → `time-calculator` (media-utils-business-social); preset {"mode":"working-days"}
- `add-days` → `time-calculator` (media-utils-business-social); preset {"mode":"add-days"}
- `random-color` → `random-number` (media-utils-business-social); preset {"mode":"random-color"}
- `random-name` → `random-number` (media-utils-business-social); preset {"mode":"random-name"}
- `random-picker` → `random-number` (media-utils-business-social); preset {"mode":"random-picker"}
- `dice-roller` → `random-number` (media-utils-business-social); preset {"mode":"dice-roller"}
- `roman-numerals` → `scientific-calculator` (media-utils-business-social); preset {"mode":"roman-numerals"}
- `number-to-words` → `scientific-calculator` (media-utils-business-social); preset {"mode":"number-to-words"}
- `amount-in-words` → `scientific-calculator` (media-utils-business-social); preset {"mode":"amount-in-words"}
- `timer` → `stopwatch` (media-utils-business-social); preset {"mode":"timer"}
- `pomodoro-timer` → `stopwatch` (media-utils-business-social); preset {"mode":"pomodoro"}
- `calorie-calculator` → `bmi-calculator` (media-utils-business-social); preset {"mode":"calorie-calculator"}
- `age-calculator` → `bmi-calculator` (media-utils-business-social); preset {"mode":"age-calculator"}
- `fuel-cost-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"fuel-cost-calculator"}
- `electricity-cost-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"electricity-cost-calculator"}
- `pace-calculator` → `bmi-calculator` (media-utils-business-social); preset {"mode":"pace-calculator"}
- `noise-generator` → `tone-generator` (media-utils-business-social); preset {"mode":"noise-generator"}
- `metronome` → `tone-generator` (media-utils-business-social); preset {"mode":"metronome"}
- `salary-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"salary-calculator"}
- `roi-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"roi-calculator"}
- `freelance-rate-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"freelance-rate-calculator"}
- `receipt-generator` → `invoice-generator` (media-utils-business-social); preset {"kind":"receipt-generator"}
- `quote-generator` → `invoice-generator` (media-utils-business-social); preset {"kind":"quote-generator"}
- `bill-generator` → `invoice-generator` (media-utils-business-social); preset {"kind":"bill-generator"}
- `expense-report` → `invoice-generator` (media-utils-business-social); preset {"kind":"expense-report"}
- `packing-slip` → `invoice-generator` (media-utils-business-social); preset {"kind":"packing-slip"}
- `profit-margin` → `compound-interest` (media-utils-business-social); preset {"mode":"profit-margin"}
- `markup-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"markup-calculator"}
- `break-even-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"break-even-calculator"}
- `revenue-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"revenue-calculator"}
- `commission-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"commission-calculator"}
- `roas-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"roas-calculator"}
- `conversion-rate` → `compound-interest` (media-utils-business-social); preset {"mode":"conversion-rate"}
- `ctr-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"ctr-calculator"}
- `cpm-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"cpm-calculator"}
- `cpc-calculator` → `compound-interest` (media-utils-business-social); preset {"mode":"cpc-calculator"}
- `invoice-hours` → `invoice-generator` (media-utils-business-social); preset {"kind":"invoice-hours"}
- `purchase-order` → `invoice-generator` (media-utils-business-social); preset {"kind":"purchase-order"}
- `proforma-invoice` → `invoice-generator` (media-utils-business-social); preset {"kind":"proforma-invoice"}
- `credit-note` → `invoice-generator` (media-utils-business-social); preset {"kind":"credit-note"}
- `social-character-counter` → `text-analyzer` (text-data-dev); preset {"focus":"social"}
- `social-image-resizer` → `social-image-maker` (media-utils-business-social); preset {"platform":"social-image-resizer"}
- `instagram-post-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"instagram-post-image"}
- `instagram-story-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"instagram-story-image"}
- `x-post-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"x-post-image"}
- `x-header-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"x-header-image"}
- `linkedin-post-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"linkedin-post-image"}
- `linkedin-banner-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"linkedin-banner-image"}
- `youtube-thumbnail-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"youtube-thumbnail-image"}
- `youtube-banner-image` → `social-image-maker` (media-utils-business-social); preset {"platform":"youtube-banner-image"}
- `profile-picture-maker` → `social-image-maker` (media-utils-business-social); preset {"platform":"profile-picture-maker"}
- `line-break-formatter` → `caption-formatter` (media-utils-business-social); preset {"mode":"line-break-formatter"}
- `hashtag-formatter` → `caption-formatter` (media-utils-business-social); preset {"mode":"hashtag-formatter"}
- `thread-splitter` → `caption-formatter` (media-utils-business-social); preset {"mode":"thread-splitter"}
- `passphrase-generator` → `password-generator` (pdf-files-security); preset {"mode":"passphrase"}
- `exif-remover` → `exif-viewer` (pdf-files-security); preset {"mode":"remove"}
- `jwt-inspect` → `jwt-decoder` (pdf-files-security); preset {"mode":"inspect"}
- `random-hex` → `password-generator` (pdf-files-security); preset {"mode":"hex"}
- `random-base64` → `password-generator` (pdf-files-security); preset {"mode":"base64"}
- `pin-generator` → `password-generator` (pdf-files-security); preset {"mode":"pin"}
- `video-frames` → `video-inspector` (media-utils-business-social); preset {"op":"video-frames"}
- `video-trim` → `video-inspector` (media-utils-business-social); preset {"op":"video-trim"}
- `audio-waveform` → `audio-inspector` (media-utils-business-social); preset {"op":"audio-waveform"}
- `video-thumbnails` → `video-inspector` (media-utils-business-social); preset {"op":"video-thumbnails"}
- `video-to-gif` → `gif-maker-media` (media-utils-business-social); preset {"source":"video"}
- `audio-spectrogram` → `audio-inspector` (media-utils-business-social); preset {"op":"audio-spectrogram"}
- `extract-audio` → `video-inspector` (media-utils-business-social); preset {"op":"extract-audio"}
- `audio-volume` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-volume"}
- `audio-fade` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-fade"}
- `video-crop` → `video-inspector` (media-utils-business-social); preset {"op":"video-crop"}
- `video-compress` → `video-inspector` (media-utils-business-social); preset {"op":"video-compress"}
- `video-resize` → `video-inspector` (media-utils-business-social); preset {"op":"video-resize"}
- `mute-video` → `video-inspector` (media-utils-business-social); preset {"op":"mute-video"}
- `webcam-recorder` → `screen-recorder` (media-utils-business-social); preset {"mode":"webcam-recorder"}
- `voice-recorder` → `screen-recorder` (media-utils-business-social); preset {"mode":"voice-recorder"}
- `audio-speed` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-speed"}
- `audio-tempo` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-tempo"}
- `audio-pitch` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-pitch"}
- `reverse-audio` → `audio-trimmer` (media-utils-business-social); preset {"op":"reverse-audio"}
- `normalize-audio` → `audio-trimmer` (media-utils-business-social); preset {"op":"normalize-audio"}
- `remove-silence` → `audio-trimmer` (media-utils-business-social); preset {"op":"remove-silence"}
- `stereo-to-mono` → `audio-trimmer` (media-utils-business-social); preset {"op":"stereo-to-mono"}
- `audio-converter` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-converter"}
- `audio-joiner` → `audio-trimmer` (media-utils-business-social); preset {"op":"audio-joiner"}
- `frequency-sweep` → `tone-generator` (media-utils-business-social); preset {"mode":"frequency-sweep"}
- `binaural-beats` → `tone-generator` (media-utils-business-social); preset {"mode":"binaural-beats"}
- `dtmf-generator` → `tone-generator` (media-utils-business-social); preset {"mode":"dtmf-generator"}
- `video-rotate` → `video-inspector` (media-utils-business-social); preset {"op":"video-rotate"}
- `video-speed` → `video-inspector` (media-utils-business-social); preset {"op":"video-speed"}
- `video-converter` → `video-inspector` (media-utils-business-social); preset {"op":"video-converter"}
