# ToolKit Native for Apple platforms

This workspace adds native SwiftUI applications for iOS/iPadOS 16+ and macOS 13+. It does **not** replace the existing full-catalog macOS app. Nine offline tools are wired to real transforms: Base64 (encode/decode, optional data URL), Base64 Decode, URL Encoder and URL Decoder (component/full URI), HTML Entities, Word Counter, Character Counter, Line Counter and Remove Empty Lines. The search list only shows these available tools. No browser engine, SDK key, network service, or external package is used at runtime.

Enter or open UTF-8 text, run a tool, then copy, share or save the plain-text result. The app does not automatically read the clipboard or persist inputs. Sharing and saving are explicit system actions. Processing is bounded to 256 KiB of UTF-8 input. Input larger than that, malformed input, and unavailable files produce errors rather than empty successes. On macOS file access is sandboxed to user selections.

## Build and test

Run from this directory in a checkout that includes the sibling `../contracts/text-tools.v1.json`:

```sh
swift test
xcodegen generate
open ToolKitNative.xcodeproj
```

Use Xcode with the iOS/macOS SDKs and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Select **ToolKit-macOS** or **ToolKit-iOS**; Run launches the native executable. UI tests navigate from the real launch screen, enter text and verify the transformed output. No account, release signing or store upload is needed to test the Mac or Simulator builds.

```sh
xcodebuild test -project ToolKitNative.xcodeproj -scheme ToolKit-macOS -destination 'platform=macOS'
xcrun simctl list devices available
# Substitute the UUID of an available iPhone simulator on this runner:
xcodebuild test -project ToolKitNative.xcodeproj -scheme ToolKit-iOS -destination "platform=iOS Simulator,id=$SIMULATOR_UDID"
```

The SwiftPM suite checks the shared web fixtures, limits, Unicode edge cases and round trips. Its success on Linux is evidence for processing, not proof that SwiftUI renders or a device picker works. Before release also exercise file selection (including a permissions failure), invalid UTF-8, oversized files, share-sheet cancellation, Dynamic Type, VoiceOver, and exporting a result on each target.

The app and its shared core use [SwiftUI FileDocument](https://developer.apple.com/documentation/swiftui/filedocument), platform file pickers, and [Foundation Base64](https://developer.apple.com/documentation/foundation/data/base64encodedstring(options:)). Other catalog entries, the existing macOS-only menu integrations, distribution, and broader device/accessibility verification are not claimed here.

### Reproduce the core microbenchmark

```sh
swiftc -O Sources/ToolKitCore/*.swift Bench/main.swift -o "${TMPDIR:-/tmp}/toolkit-core-bench" && "${TMPDIR:-/tmp}/toolkit-core-bench"
```

This consumes each result, excludes one warmup, and reports median and a sampled upper percentile for 19 runs per size/operation. It is not a launch-time, energy, or hardware benchmark. Use Instruments on a real Mac and iPhone before making performance claims about the app.
