# Native coverage and release criteria

A catalog entry is not an implementation. A native control is not a tested workflow. Do not replace the existing macOS application or advertise full native parity from a route count.

## Reproduce the baseline

From the repository root, on Node 22.18+ after `npm ci`:

    node native/docs/catalog.mjs
    node native/docs/check-vectors.mjs

For a split checkout set `TOOLKIT_ROOT` to the repository root. To accept an intentional web catalog change, run `catalog.mjs --write`, review the snapshot diff and update affected native tests. The checker loads the production typed registry rather than assuming every feature filename or category placement is a distinct tool. It cross-checks every source row and category, records aliases, input, preview, exports, web implementation and presence of a custom surface for that implementation. The final digest flags changes to descriptions, options (including defaults), presets, accepted inputs, multi-file support and action/hint contracts. Titles, translations and screen behavior need separate checks. A green catalog check is **not** evidence that the native ports implement the snapshot.

On web commit `8ab9f6a49a9d770a119ceba9bbf4e7fa3f9ac75c`: **546 unique routes, 694 category placements, 117 referenced web implementation IDs, 176 routes referencing an implementation with a custom surface.** A shared implementation dispatches different presets; testing one generic engine is not coverage of all its tool routes. The career category is informational. See `catalog-baseline.json` for every slug and its primary planning lane. Lanes are triage suggestions, not an assertion that a platform framework supplies the whole feature.

## Implementation boundaries

| Lane | Candidate local Apple / Android approach | Acceptance wrinkle |
|---|---|---|
| compute, data | Foundation/Swift standard library; Kotlin/JVM standard library, appropriate bundled parsers | Check byte vs code point vs grapheme vs UTF-16 counts, Unicode normalization, numeric overflow, locale, BOM and malformed input; stream large inputs. Use fixture parity, not equal names. |
| offline-code-text | Local string representation + encoding | The web HTTP Client *generates* request code, it doesn't transmit requests. Do not contact a destination, execute generated text, or persist headers. |
| graphics | [Core Image](https://developer.apple.com/documentation/coreimage), [Image I/O](https://developer.apple.com/documentation/imageio); [Android graphics](https://developer.android.com/reference/android/graphics/package-summary) | Probe read **and** write codec for this OS. Preserve orientation/alpha and match the actual format, extension, MIME and dimensions. Do not label PNG bytes WebP. |
| document | [PDFKit](https://developer.apple.com/documentation/pdfkit); [PdfRenderer](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer) and licensed on-device document engine as needed | A renderer is not an Office converter, signing or redaction engine. Validate encrypted or unsupported imports without overwriting. Redaction requires irrecoverable removal in export, not an overlay; never claim before independent verification. |
| files | [Apple document picker](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller), AppKit panels; [Storage Access Framework](https://developer.android.com/guide/topics/providers/document-provider) | User-selected access, revocation, cloud-provider cancellation, duplicates, odd filenames, small disk and export failures. Never broaden access or delete inputs for parity. |
| av | [AVFoundation](https://developer.apple.com/documentation/avfoundation); [Media3 Transformer](https://developer.android.com/media/media3/transformer) | Inspect actual container, dimensions, duration, sample rate, audio/video sync; unsupported codec must fail clearly without fake export. Reclaim temp files on cancellation. |
| capture | [ScreenCaptureKit on Mac](https://developer.apple.com/documentation/screencapturekit), [ReplayKit](https://developer.apple.com/documentation/replaykit) subject to OS availability; [Android MediaProjection](https://developer.android.com/media/grow/media-projection), platform camera/mic | User action and OS consent each time required, visible recording/stop, interruption and revocation handling. No silent capture. Don't assert system-audio capture on unsupported configurations. |
| runtime | Hardware keyboard event handling; isolated rendering if product requires it | A native app doesn't have a browser user agent. Clearly distinguish pasted UA inspection from actual app/OS details. Don't impersonate a web browser or execute user code with app permissions. |
| privacy | [CryptoKit](https://developer.apple.com/documentation/cryptokit), [Android cryptography](https://developer.android.com/privacy-and-security/cryptography) | System entropy; known-answer tests, explicit algorithm/encoding, no logs/backups/recents for secrets. State any incompatible format. Do not manufacture data or implement offensive automation. |

No default server fallback. Denied permission, missing model/codec and an unsupported capability are distinct outcomes; offer a clearly named, user-chosen alternative (for example, import an existing recording). No input or clipboard content should migrate to another service or renderer without an explicit action. Export must not overwrite an input by default.

## Beyond the tool count

* Shell: discover by name/category, run via slug/deep link, Back, recent tools/files, favorites, projects/PDF sessions, settings/privacy and erase, keyboard shortcuts and discoverable non-keyboard equivalents, paste/drop/open/share, export, cancellation, progress/error, offline launch. Web shell includes eight URL locales (en/zh/ja/es/fr/de/hi/ar); verify RTL and platform text scaling separately.
* Existing `macapp` combines a WebKit catalog and **15 native menu actions**, not 546 pure Swift engines: keep awake; image OCR; audio transcription/cleanup; merge videos; replace audio; burn subtitles; download video from URL; dictation; file search; summarize clipboard; choose output folder; install FFmpeg; download local models; translate clipboard. Keep available while the separate native shell matures. Before porting: evaluate OS-specific availability, local model, hardware, licensing, privacy and explicit external/installation consent. Mobile does not have Homebrew or arbitrary desktop file access; document a narrower equivalent, never offer a non-working button.
* Keep applicable platform requirements separate from unavailable abilities. In **supported** counts include only paths actually offered; in **parity** counts include a route only after the advertised modes/options, imports, preview, error/cancel path and exports have passed on that OS. A web fallback, hidden link, snapshot or portable-engine test is not native end-to-end coverage.

## Acceptance and performance evidence

For **each** platform and claimed slug maintain: commit, OS, device/image, native entry point, fixture IDs and run artifact. Link regressions to the originating slug and option. Use small explicit byte-for-byte goldens when possible; for PDFs/media also decode with an independent reader and assert contents. `common-vectors.json` contains triples [slug, input, expected output]; null requires an error (not empty success). `check-vectors.mjs` verifies the vectors against the web production engine with its registry preset. These initial vectors verify selected text operations, not the UI, file export, or all 546 tools.

Proposed release gates (targets, not measured results):

1. Real release build cold launch to interactive search p95 under 1.0 s over 30 independent starts on each named physical reference device. Search 546 catalog rows p95 under 100 ms; tab navigation must remain interactive during a 10 MiB file transformation. Record duration, device, OS, input and peak memory; report failed/canceled and outlier runs separately. For routes with smaller declared limits, test the maximum and first rejected input.
2. Full UI run: launch offline, find tool, type/pick data, run, check output, share/export to temp file and open it in independent reader. Repeat after background/foreground, rotation/resize and process death as applicable. Include rejected/missing/empty/malformed inputs.
3. Inspect storage and network with synthetic sensitive input after success, cancellation, restart and explicit erase. No unexpected network or plaintext content in logs, crash reports, recents or temporary files. Respect allowed explicit storage/export actions.
4. Accessibility: VoiceOver/TalkBack controls, logical focus and result announcement, larger text, keyboard-only workflows, reduced motion, dark appearance and contrast. Require device checks; a simulator or static code check isn't a physical performance or permission test.
5. No download/install, store listing or parity claim until build IDs and actual platform results support it. Sign/release decisions are separate.
