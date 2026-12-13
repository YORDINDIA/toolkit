import Foundation

/// Slug-keyed engine dispatch. Shared web implementations may be split
/// across packages by slug, so factories register per-slug engines.
/// Lead-owned file: workers add a factory `engines()` function in their
/// package file and the lead merges it here after review.
public enum EngineRegistry {
    private static func packageFactories() -> [[String: any ToolEngine]] {
        [
            LegacyPackage.engines(),
            EncodingPackage.engines(),
            BusinessSocialPackage.engines(),
            UtilitiesPackage.engines(),
            PrivacyPackage.engines(),
            DataPackage.engines(),
            DeveloperCodePackage.engines(),
            GraphicsEffectsPackage.engines(),
            PdfPagesPackage.engines(),
            RuntimeHttpPackage.engines(),
            GraphicsCorePackage.engines(),
            AudioPackage.engines(),
            TextMarkdownPackage.engines(),
            FilesPackage.engines(),
            CapturePackage.engines(),
            PdfInspectPackage.engines(),
            GraphicsGeneratorsPackage.engines(),
            VideoPackage.engines(),
        ]
    }

    public static let enginesBySlug: [String: any ToolEngine] = {
        var merged: [String: any ToolEngine] = [:]
        for factory in packageFactories() {
            for (slug, engine) in factory {
                merged[slug] = engine
            }
        }
        return merged
    }()

    public static func engine(for slug: String) -> any ToolEngine {
        enginesBySlug[slug] ?? UnsupportedEngine(slug: slug)
    }

    /// Routes that are registered but cannot run because the platform lacks a
    /// required codec or rasterizer. The UI reads this so it can explain the
    /// limit before a run fails.
    public static let unsupportedReasons: [String: String] = {
        var reasons: [String: String] = [
            "pdf-to-webp": "WebP encoding is not available on this device. Choose PNG or JPEG.",
            "jpg-to-webp": "WebP encoding is not available on this device. Choose PNG or JPEG.",
            "png-to-webp": "WebP encoding is not available on this device. Choose PNG or JPEG.",
        ]
        #if os(iOS)
        reasons["svg-to-png"] = "SVG rasterization is not available on iOS. Use the SVG review tools, or convert on a Mac."
        #endif
        return reasons
    }()

    public static func unsupportedReason(for slug: String) -> String? {
        unsupportedReasons[slug]
    }

    public static func isSupported(slug: String) -> Bool {
        enginesBySlug[slug] != nil && unsupportedReasons[slug] == nil
    }

    public static func run(
        spec: ToolSpec,
        text: String? = nil,
        files: [NamedBytes] = [],
        userValues: [String: OptionValue] = [:],
        locale: String = "en",
        progress: ProgressSink = NullProgressSink()
    ) async throws -> ToolOutput {
        let input = ToolInput(
            slug: spec.id,
            text: text,
            files: files,
            options: spec.optionBag(userValues: userValues),
            locale: locale
        )
        return try await engine(for: spec.id).run(input, progress: progress)
    }
}
