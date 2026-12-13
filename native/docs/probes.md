# Wave 0 capability probes (2026-12-13, Xcode 27.2, macOS host)

Run with standalone Swift probes against ImageIO and PDFKit. iOS simulator
verification is still required where noted; macOS results do not prove iOS.

## Image encode (`CGImageDestinationCreateWithData` + finalize, 4x4 image)

| Format | Result |
|---|---|
| PNG `public.png` | encode ok |
| JPEG `public.jpeg` | encode ok |
| WebP `org.webmproject.webp` | **FAIL**; not in `CGImageDestinationCopyTypeIdentifiers()` |
| AVIF `public.avif` | encode ok; in supported types |
| HEIC `public.heic` | encode ok |
| BMP `com.microsoft.bmp` | encode ok |
| GIF `public.gif` | **FAIL** with naive add-image; needs property dict investigation |
| TIFF `public.tiff` | encode ok |

Decisions:

1. WebP encode: do not claim ImageIO support. Graphics workers either add an
   isolated libwebp module or mark WebP-export routes unsupported with reason
   `codec`. WebP **decode** must be probed separately.
2. AVIF encode works on this host. Verify on iOS simulator before claiming.
3. GIF: graphics worker must probe with `kCGImagePropertyGIFDelayTime` and
   multi-frame destinations, or write GIF via a hand encoder.

## PDF encryption (PDFKit)

Correct Swift option members are `.ownerPasswordOption`, `.userPasswordOption`,
and `.accessPermissionsOption` on `PDFDocumentWriteOption`. Raw string keys do
not encrypt.

Probe result: writing a 1-page PDF with owner + user passwords and permissions
0 produced 1364 bytes with `/Encrypt` present. Reopening reports `isLocked`.
User password unlocks with `permissionsStatus` 1. Owner password unlocks with
`permissionsStatus` 2.

Decision: `pdf-protect`, `pdf-change-password`, and `pdf-restrict` use PDFKit
`dataRepresentation(options:)`. The worker must verify permission mapping from
web options (`allowPrinting`, `allowCopying`, `allowEditing`) to
`PDFAccessPermissions`, and cross-check that web-produced encrypted files open
in PDFKit and vice versa. Encryption algorithm compatibility with the web
AES-256 output is a test, not an assumption.

## SVG

`NSImage(data:)` accepts SVG data on this macOS host. There are no SVG raster
symbols in the iOS SDK headers. Decision: verify `UIImage` SVG handling in the
iOS simulator (graphics-core worker). If absent, `svg-to-png` uses the custom
subset renderer or returns `unsupported(codec)`; sanitize/optimize/inspect
tools operate on XML text and do not need rasterization.

## GIF encode (resolved during integration)

Animated GIF encode works. The destination type is `com.compuserve.gif`
(`UTType.gif.identifier`), not `public.gif`. Add
`kCGImagePropertyGIFDelayTime` per frame and `kCGImagePropertyGIFLoopCount`
at the top level. Probe: 2 frames finalize, header `GIF87a`,
`CGImageSourceGetCount == 2`. `video-to-gif` and `gif-maker-media` use this.
Graphics-core workers found the nil-destination failure with the wrong UTI;
their gif/webp presets return typed `unsupported(codec)` and can be upgraded.

## WebP decode

ImageIO decodes WebP (`org.webmproject.webp`) on the macOS host (verified with
a PIL lossless fixture in GraphicsCoreTests). WebP encode remains unavailable:
the type is absent from `CGImageDestinationCopyTypeIdentifiers()`. iOS
simulator verification of WebP decode and AVIF encode is still pending.

## NSValue CGRect label differs by platform

`NSValue(rect:)` compiles on macOS only. iOS requires `NSValue(cgRect:)`.
Use `#if os(macOS)` branches where a `kCGPDFContextMediaBox` value is built
(see PdfInspectCore.buildPdf).

## Integration gate result (2026-12-13)

All 17 packages merged behind `EngineRegistry`. macOS SPM suite: 402 tests,
0 failures. iOS simulator build: succeeded (`CODE_SIGNING_ALLOWED=NO`).
iOS UI test `ToolFlowTests.testLaunchAndEncode`: passed. macOS app target
build: succeeded. Scorecard: 542 verified, 4 unsupported, 0 untested
(`check-scorecard --release` passes). No `WKWebView`/`JavaScriptCore`
reference exists under `native/apple/Sources` or `native/apple/App`.
Signed archive still blocked: no App ID, App Store profile, or App Store
Connect record for `com.yord.toolkit.native.ios` exists yet.
