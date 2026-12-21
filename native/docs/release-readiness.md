# Mobile release checklist

## Shared checks

- Run the catalog and fixture checks in [the coverage inventory](README.md) after changing tool behavior.
- On each target, test invalid input, cancellation, a large file, an interrupted export, a successful export and reopening the exported data. Check labels and focus with screen readers, a large text size, light and dark appearance and a small screen.
- Review the privacy policy and support links on the public site. Compare actual network, clipboard, storage and sharing behavior with the store privacy answers. Capture new screenshots from the release candidate.

## Android

The Android build includes 546 catalog entries. Verify Android WebView support and capture permissions before advertising device-specific features. Use the operations in [the Android README](../android/README.md) for acceptance testing and store copy. Suggested short description:

> Edit images and PDFs, convert files, and work with text offline.

1. Confirm the application ID and choose a version code above any previously uploaded build. Verify current Play target SDK and testing requirements in the developer account.
2. Run the Android build, lint and connected tests. Exercise API 26 and API 36, including edge-to-edge insets, the software keyboard, rotation and selection of cloud-backed documents.
3. Build the release bundle. Sign with the app's upload key using the team's secure signing process. Verify the signature and test installation through the internal track before rollout.
4. Complete the listing, content rating, Data safety, privacy and distribution sections. Verify the final merged manifest and bundle contents against those answers.

## iPhone

The iPhone app lists unsupported conversions with explanations. Check [store metadata](app-store-metadata.md) against the actual build. The scorecard records engine evidence and does not certify device behavior.

1. Run the [Apple tests](../apple/README.md) and test the oldest supported iOS version and the current release. On a real iPhone, check permission refusal, camera, microphone, screen recording, file providers, multi-file sharing and cancellation.
2. Verify signing team, bundle ID and build number. Generate the project with XcodeGen and archive the ToolKit-iOS scheme on a Mac. Inspect the archive for the app icon, privacy manifest and usage strings.
3. Review the HTTP client transport exception and its justification, privacy answers and [export compliance](export-compliance.md) with the release owner.
4. Validate the archive in Xcode Organizer and exercise a signed TestFlight build before submission.
