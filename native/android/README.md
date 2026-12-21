# ToolKit for Android

The app builds all 546 catalog entries from the website registry. Kotlin and Jetpack Compose provide search, category filters, favorites, recent tools, navigation, standard forms and result actions. The APK includes the website engines and specialist editors, which run locally in Android System WebView. Keep WebView current for worker, canvas and media API support. Some codecs and capture features vary by device.

File and folder access uses Android document pickers. The app requests no internet or broad storage permission. Camera and audio requests are scoped to user-initiated capture. Screen recording uses Android MediaProjection with system consent, MP4 output and an optional microphone. On Android 10 or later you can select permitted media and game playback instead of the microphone. The app saves favorite and recent tool IDs locally. Use **Recent → Clear history** to remove the recent list.

## Kotlin quick editors

Nine tools have additional Kotlin shortcuts. Open the full editor for the website engine and options.

| Tool ID | Implemented operations |
| --- | --- |
| `base64`, `base64-decode` | Encode UTF-8 text, optional data URL; decode padded Base64 or a data URL to text, including replacement for malformed UTF-8. |
| `url-encoder`, `url-decoder` | Encode/decode a component or an entire URI. A literal plus sign is not treated as a space. |
| `html-entities` | Escape HTML text, shown as literal markup rather than rendered HTML. |
| `word-counter`, `character-counter`, `line-counter` | Unicode word/unique-word counts; UTF-16 character/UTF-8 byte counts; blank, nonblank and longest-line counts. |
| `remove-empty-lines` | Remove blank lines and normalize CRLF separators to LF. |

In the Kotlin quick editors, processing runs on-device. Open text files through the Android system document picker, then copy, share or save results through explicit system actions. No network/storage permission, automatic clipboard reads, account, analytics or input persistence. Configuration changes retain the current input in memory; leaving a tool or process death clears it. A document provider selected by the user can itself be cloud-backed. Inputs are bounded to 65,536 UTF-16 units and result preview to 8,192; saving writes the complete output.

## Build and test

Use Node 24, JDK 17, the Gradle 8.11.1 wrapper and Android SDK 36. Run `npm ci` at the repository root. From this directory run

    ./gradlew :app:assembleDebug :app:testDebugUnitTest :app:assembleDebugAndroidTest
    ./gradlew :app:connectedDebugAndroidTest
    ./gradlew :app:bundleRelease :app:lintRelease

For the bundled engine checks, run from the repository root after building the app.

    node_modules/.bin/tsc -p native/android/runtime
    npx playwright install chromium
    node native/android/checks/runtime.mjs

This checks catalog equality, loads each editor, runs a sample per tool and reads the first available export. Chromium uses simulated inputs for camera, microphone and display capture. Results are written to `app/build/generated/runtime-results.json` under this directory. The Android instrumentation suite separately exercises the installed WebView on non-capture samples. Test the four permission-based flows manually, including cancellation, denial, saving, playback and releasing capture after leaving.

Use the second Gradle command on an attached Android 8+ device or emulator. Install the debug build with `adb install -r app/build/outputs/apk/debug/app-debug.apk`. The third command builds an unsigned bundle in `app/build/outputs/bundle/release/` and checks release lint. Keep the upload key outside the checkout. See [release readiness](../docs/release-readiness.md).

Portable cross-platform contract check with `kotlinc`, Java 17+, Python 3, from this directory:

    kotlinc app/src/main/java/dev/yord/toolkit/Engine.kt checks/ContractRunner.kt -include-runtime -d /tmp/toolkit-contract.jar
    python3 checks/run-contracts.py .. /tmp/toolkit-contract.jar

The parent directory must contain `contracts/text-tools.v1.json` and `docs/common-vectors.json`. Those suites compare the same canonical operations with pinned web outputs, including valid Unicode, malformed Base64/percent encoding, BOMs, reserved URI characters and data URLs. The script also exercises text analytics and size bounds.

## Device acceptance checklist

- Search by title, category and slug; verify no-match recovery and that system Back restores the search filter.
- With TalkBack, use headings, labels and the option switch. With an external keyboard, tab through controls and activate Run / Save without tapping.
- Rotate while editing and after running; verify the current data remains. Back out and reopen; input must be cleared.
- Open a valid UTF-8 text file, an invalid UTF-8 file, and an oversized file. Verify clear errors and that existing input is retained.
- Copy, share, and save a short and long result as text. Verify output bytes, cancel without writing, and try an unwritable provider.
- Exercise errors, retry, dark mode, large fonts and the on-screen keyboard on a small phone. These are device checks, not claims of manual verification.

No media/PDF workflows, arbitrary binary file inputs, binary Base64 exports, share-in intents, a general web fallback, or device performance benchmark is claimed in this slice.
