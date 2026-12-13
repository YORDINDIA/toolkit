import Foundation

private func requiredText(_ input: ToolInput) throws -> String {
    guard let t = input.text else {
        throw EngineError.invalidInput(slug: input.slug, message: "Enter text first.")
    }
    return t
}

private func legacyText(_ tool: LocalTool, _ input: ToolInput, decode: Bool = false, dataURL: Bool = false, fullURI: Bool = false) throws -> ToolOutput {
    let text = try requiredText(input)
    do {
        return .text(try tool.run(text, decode: decode, dataURL: dataURL, fullURI: fullURI))
    } catch let e as LocalTool.Problem {
        let msg = e.errorDescription ?? "Invalid input."
        if msg.contains("no larger") {
            throw EngineError.tooLarge(slug: input.slug, message: msg)
        }
        throw EngineError.invalidInput(slug: input.slug, message: msg)
    }
}

public struct Base64LegacyEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let mode = input.options.string("mode", default: input.slug == "base64-decode" ? "decode" : "encode")
        let dataURL = input.options.bool("dataUrl") || input.options.bool("dataURL")
        return try legacyText(.base64, input, decode: mode == "decode", dataURL: dataURL)
    }
}

public struct UrlLegacyEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let mode = input.options.string("mode", default: "")
        let fullURI = mode == "uri" || input.options.bool("fullURI") || input.options.bool("fullUri")
        if input.slug == "url-decoder" || mode == "url-decoder" || mode == "decode" {
            let out = try legacyText(.urlDecode, input, fullURI: fullURI)
            return out
        }
        return try legacyText(.urlEncode, input, fullURI: fullURI)
    }
}

public struct HtmlEntitiesLegacyEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        var out = try legacyText(.htmlEntities, input)
        // Web preview kind for this route is html; text content is the export.
        out.preview = PreviewPayload(kind: .html, text: out.text, html: out.text)
        return out
    }
}

public struct TextAnalyzerLegacyEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        switch input.slug {
        case "word-counter":
            return try legacyText(.wordCounter, input)
        case "character-counter":
            return try legacyText(.characterCounter, input)
        case "line-counter":
            return try legacyText(.lineCounter, input)
        default:
            throw EngineError.unsupported(slug: input.slug, reason: "This analyzer is not available in the native app yet.")
        }
    }
}

public struct TextCleanerLegacyEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        guard input.slug == "remove-empty-lines" else {
            throw EngineError.unsupported(slug: input.slug, reason: "This text tool is not available in the native app yet.")
        }
        return try legacyText(.removeEmptyLines, input)
    }
}

public enum LegacyPackage {
    public static func engines() -> [String: any ToolEngine] {
        let b64 = Base64LegacyEngine()
        let url = UrlLegacyEngine()
        let html = HtmlEntitiesLegacyEngine()
        let analyzer = TextAnalyzerLegacyEngine()
        let cleaner = TextCleanerLegacyEngine()
        return [
            "base64": b64,
            "base64-decode": b64,
            "url-encoder": url,
            "url-decoder": url,
            "html-entities": html,
            "word-counter": analyzer,
            "character-counter": analyzer,
            "line-counter": analyzer,
            "remove-empty-lines": cleaner,
        ]
    }
}
