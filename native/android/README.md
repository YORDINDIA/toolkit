# ToolKit for Android (native preview)

A Kotlin / Jetpack Compose application, not a browser shell. Only runnable operations appear in search. This is an early native slice, **not parity with the full web catalog**.

| Tool ID | Implemented operations |
| --- | --- |
| `base64`, `base64-decode` | Encode UTF-8 text, optional data URL; decode padded Base64 or a data URL to text, including replacement for malformed UTF-8. |
| `url-encoder`, `url-decoder` | Encode/decode a component or an entire URI. A literal plus sign is not treated as a space. |
| `html-entities` | Escape HTML text, shown as literal markup rather than rendered HTML. |
| `word-counter`, `character-counter`, `line-counter` | Unicode word/unique-word counts; UTF-16 character/UTF-8 byte counts; blank, nonblank and longest-line counts. |
| `remove-empty-lines` | Remove blank lines and normalize CRLF separators to LF. |

Each tool runs on-device. Open text files through the Android system document picker, then copy, share or save results through explicit system actions. No network/storage permission, automatic clipboard reads, account, analytics or input persistence. Configuration changes retain the current input in memory; leaving a tool or process death clears it. A document provider selected by the user can itself be cloud-backed. Inputs are bounded to 65,536 UTF-16 units and result preview to 8,192; saving writes the complete output.

## Build and test

With JDK 17, Gradle **8.9**, and Android SDK 35, from this directory:

    ./gradlew :app:assembleDebug :app:testDebugUnitTest :app:assembleDebugAndroidTest
    ./gradlew :app:connectedDebugAndroidTest

Use the second command on an attached Android 8+ device or emulator. Install the debug build with `adb install -r app/build/outputs/apk/debug/app-debug.apk`. No release signing configuration or store publication is included.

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
