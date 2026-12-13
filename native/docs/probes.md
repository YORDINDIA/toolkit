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
