# ToolKit native apps

This is the first offline native slice, not a replacement for the existing `macapp` bundle and not a release. The web catalog remains the reference for intended tool behavior.

- **macOS and iOS:** shared SwiftUI app source and a portable Swift processing package in [apple](apple). XcodeGen produces distinct app targets. Apple has file import, share and text export via system UI.
- **Android:** native Kotlin/Compose app in [android](android). The app requests no network or broad file permission; Save uses the system document picker.
- **Shared acceptance:** [contracts](contracts) contains option-aware text fixtures checked against the production Web tool engines. The [coverage inventory](docs) tracks all web routes and defines when a capability may be called native end-to-end.

Inputs and outputs should stay on the device and should not be persisted unless the person chooses to save or share. Platform-specific input limits are documented rather than implying support for arbitrary files. No accounts, signing credentials, or external service setup are needed for the local checks.

## Build and test

After installing Xcode and XcodeGen, open the generated project or run its `ToolKit-macOS` and `ToolKit-iOS` schemes:

    cd native/apple
    swift test
    xcodegen generate
    xcodebuild test -scheme ToolKit-macOS -destination 'platform=macOS'

For iOS use an installed iPhone simulator shown by `xcrun simctl list devices available`. On Android use JDK 17, Gradle 8.9 and Android SDK 35:

    cd native/android
    ./gradlew --no-daemon testDebugUnitTest assembleDebug
    ./gradlew --no-daemon connectedDebugAndroidTest

The second Android command needs a connected emulator or device. Shared fixtures verify the local engines, but do not replace the app UI tests or physical-device release checks. No store submission, signed installer, download, or platform-wide performance claim is part of this slice.
