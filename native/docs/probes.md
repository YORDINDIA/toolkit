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

## GIF encode enabled in native presets (2026-12-13)

`gcAssertEncodable` no longer rejects GIF. `image-convert --format gif`
finalizes through `com.compuserve.gif`, and `GraphicsCoreTests` asserts the
`GIF89a` header. WebP encode still throws `unsupported(codec)`. The iOS
picker hides WebP, and `image-optimizer` / `batch-images` seed PNG instead.

## Live capture surfaces (2026-12-13)

The iOS app wires five capture sheets to the existing capture engines:
`webcam-photo` (AVCapturePhotoOutput), `qr-scanner` (AVCaptureMetadataOutput,
still photo plus payload fallback), `voice-recorder` (AVAudioRecorder M4A),
`webcam-recorder` (AVCaptureMovieFileOutput), and `screen-recorder`
(ReplayKit `startCapture` plus AVAssetWriter H.264/AAC). Recording stops when
the app leaves the foreground. Camera and ReplayKit are unavailable in the
simulator, so each sheet shows a fallback and keeps file import. Device
validation is still required before external TestFlight.

## Cancellation (2026-12-13)

`EnginePipelineTests.testCancelStopsGraphicsWorkWithinOneSecond` starts a
3200x3200 sketch effect, cancels the `CancellationFlag` after 40 ms, and
requires `EngineError.cancelled` in under one second. `GFXEffectsPixelOps`
now checks the token inside per-pixel loops, `convolve`, and `boxBlur`.
`CancellationFlag` is passed through `CallbackProgressSink`, so a detached
engine task stops even when `Task.isCancelled` is false.

## Design pass and UI gate (2026-12-13)

iOS simulator `C0C97E47-E43E-4FD8-8281-519E04063B63`: six UI tests pass
(`ToolFlowTests` plus `DesignFlowTests`) in light and dark appearance.
`ToolFlowTests` also passes at `content_size accessibility-extra-large`.
Cancel test skips when the tool finishes before the control appears.
Screenshots: `/tmp/tk-attachments-light`, `/tmp/tk-attachments-dark`,
`/tmp/tk-attachments-ax3`. macOS app target builds with
`CODE_SIGNING_ALLOWED=NO`. SPM suite: 408 tests, 0 failures.

## Info.plist and ATS (2026-12-13)

The iOS target uses an explicit `Support/Info-iOS.plist`. It registers
`toolkit://tools/<slug>`, allows arbitrary loads and local networking,
carries camera, microphone, and local-network usage strings, and omits
`ITSAppUsesNonExemptEncryption` and speech recognition. The launch screen
uses the `LaunchBackground` colorset. Export steps: `export-compliance.md`.

## Release signing blocker (2026-12-13)

`xcodebuild archive` for `ToolKit-iOS` Release succeeds with the App Store
Connect API key at `~/.appstoreconnect/private_keys/AuthKey_BM853C2GAU.p8`,
but the archive is signed with the iOS Team development profile.
`xcodebuild -exportArchive -exportOptionsPlist` with `method
app-store-connect` fails with `Cloud signing permission error` and
`No profiles for 'com.yord.toolkit.native.ios' were found`. Fix one of:

1. Sign in to Xcode with the team Apple ID (Settings > Accounts), then rerun
   archive and export with `-allowProvisioningUpdates`.
2. Create an App Store distribution profile for
   `com.yord.toolkit.native.ios` in the developer portal, install it, and
   export with manual signing and the profile UUID.
3. Raise the App Store Connect API key role to App Manager or Admin.

`CODE_SIGN_IDENTITY: ""` was removed from `project.yml` so archives can be
signed. Simulator builds still succeed without signing flags.

## macOS UI tests in CI (2026-12-13)

`xcodebuild test -scheme ToolKit-macOS` cannot drive the macOS app on the
`macos-26` runner. The app launches, but the accessibility tree contains only
the menu bar and reports `Application ... Disabled`; `app.activate()` and a
window assertion do not change that. The same build shows a 900x552 window in
a local GUI session. The iOS scheme has full UI coverage in CI, so the native
workflow builds the macOS scheme and runs its UI tests only on a Mac with a
GUI session.
