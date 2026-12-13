import Foundation

// MARK: - Engine shell

public typealias DeveloperCodeHandler = @Sendable (ToolInput, ProgressSink) async throws -> ToolOutput

public struct DeveloperCodeEngine: ToolEngine {
    public let slug: String
    let handler: DeveloperCodeHandler
    public init(slug: String, handler: @escaping DeveloperCodeHandler) {
        self.slug = slug
        self.handler = handler
    }
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await handler(input, progress)
    }
}

public enum DeveloperCodePackage {
    public static func engines() -> [String: any ToolEngine] {
        var map: [String: any ToolEngine] = [:]
        func add(_ slug: String, _ handler: @escaping DeveloperCodeHandler) {
            map[slug] = DeveloperCodeEngine(slug: slug, handler: handler)
        }
        for slug in ["camel-case", "constant-case", "dot-case", "kebab-case", "lowercase",
                    "pascal-case", "path-case", "sentence-case", "slug-generator", "snake-case",
                    "title-case", "uppercase"] {
            add(slug) { input, _ in try await dcCase(input) }
        }
        add("code-to-image") { input, _ in try await dcCodeImage(input, og: false) }
        add("og-image-maker") { input, _ in try await dcCodeImage(input, og: true) }
        add("color-tools") { input, _ in try await dcColorTools(input) }
        add("contrast-checker") { input, _ in try await dcContrast(input) }
        add("cron-helper") { input, progress in try await dcCron(input, progress) }
        add("diff-checker") { input, progress in try await dcDiff(input, progress) }
        add("hex-viewer") { input, progress in try await dcHexViewer(input, progress) }
        add("conventional-commit") { input, _ in try await dcConventionalCommit(input) }
        add("git-branch-name") { input, _ in try await dcGitBranch(input) }
        add("gitignore-generator") { input, _ in try await dcGitignore(input) }
        add("whitespace-visualizer") { input, _ in try await dcWhitespace(input) }
        add("css-formatter") { input, _ in try await dcMarkup(input, kind: "css", slug: "css-formatter") }
        add("css-minifier") { input, _ in try await dcMarkup(input, kind: "css-minify", slug: "css-minifier") }
        add("html-formatter") { input, _ in try await dcMarkup(input, kind: "html", slug: "html-formatter") }
        add("html-minifier") { input, _ in try await dcMarkup(input, kind: "html-minify", slug: "html-minifier") }
        add("git-commands") { input, _ in try await dcGitCommands(input) }
        add("github-url-parser") { input, _ in try await dcGithubURL(input) }
        add("semver-calculator") { input, _ in try await dcSemverCalc(input) }
        add("semver-parser") { input, _ in try await dcSemverParse(input) }
        add("mock-json") { input, _ in try await dcMockJSON(input) }
        add("clamp-generator") { input, _ in try await dcPxTool(input, mode: "clamp-generator") }
        add("golden-ratio") { input, _ in try await dcPxTool(input, mode: "golden-ratio") }
        add("grid-calculator") { input, _ in try await dcPxTool(input, mode: "grid-calculator") }
        add("px-to-rem") { input, _ in try await dcPxTool(input, mode: "px-to-rem") }
        add("viewport-calculator") { input, _ in try await dcPxTool(input, mode: "viewport-calculator") }
        add("regex-escape") { input, _ in try await dcRegexEscape(input) }
        add("regex-library") { input, _ in try await dcRegexLibrary(input) }
        add("regex-match-extractor") { input, progress in try await dcRegexExtractor(input, progress) }
        add("regex-splitter") { input, progress in try await dcRegexSplitter(input, progress) }
        add("regex-tester") { input, progress in try await dcRegexTester(input, progress) }
        add("sql-formatter") { input, _ in try await dcSQLFormat(input) }
        add("sql-in-clause") { input, _ in try await dcSQLInClause(input) }
        add("sql-insert-generator") { input, _ in try await dcSQLInsert(input) }
        add("sql-minifier") { input, _ in try await dcSQLMinify(input) }
        add("chmod-calculator") { input, _ in try await dcChmod(input) }
        add("cidr-splitter") { input, progress in try await dcCidrSplitter(input, progress) }
        add("ip-converter") { input, _ in try await dcIPConverter(input) }
        add("ip-range-to-cidr") { input, progress in try await dcIPRange(input, progress) }
        add("ipv6-calculator") { input, _ in try await dcIPv6(input) }
        add("subnet-calculator") { input, _ in try await dcSubnet(input) }
        add("nanoid-generator") { input, progress in try await dcNanoID(input, progress) }
        add("uuid-generator") { input, progress in try await dcUUID(input, progress) }
        add("xml-formatter") { input, _ in try await dcXMLFormat(input) }
        add("xml-validator") { input, _ in try await dcXMLValidate(input) }
        add("yaml-formatter") { input, _ in try await dcYAML(input) }
        return map
    }
}

// MARK: - Shared helpers

let dcTextLimit = 10 * 1024 * 1024

func dcCheckLimit(_ slug: String, _ text: String?) throws {
    if let text, text.utf8.count > dcTextLimit {
        throw EngineError.tooLarge(slug: slug, message: "Input exceeds the 10 MiB limit.")
    }
}

func dcInvalid(_ slug: String, _ message: String) -> EngineError {
    .invalidInput(slug: slug, message: message)
}

func dcRequiredText(_ input: ToolInput) throws -> String {
    try dcCheckLimit(input.slug, input.text)
    guard let text = input.text else {
        throw dcInvalid(input.slug, "Text input is required.")
    }
    return text
}

/// JS `String(number)` for the magnitudes these tools emit.
func dcJSNum(_ v: Double) -> String {
    if v.isNaN { return "NaN" }
    if v.isInfinite { return v > 0 ? "Infinity" : "-Infinity" }
    if v == v.rounded() && abs(v) < 1e15 { return String(Int64(v)) }
    if abs(v) < 1e15, abs(v) >= 1e-6 {
        var s = String(describing: v)
        // Swift prints e.g. 0.30000000000000004 like JS shortest repr, but
        // integral-valued floats such as 2.5 are fine as-is.
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s
    }
    return String(describing: v)
}

/// JS `Number.prototype.toFixed(digits)` for finite values in normal ranges.
func dcFixed(_ v: Double, _ digits: Int) -> String {
    String(format: "%.\(digits)f", v)
}

/// Round half away from zero like `Math.round`.
func dcRound(_ v: Double) -> Double { v.rounded(.toNearestOrAwayFromZero) }

func dcClampNum(_ v: Double?, fallback: Double, min lo: Double, max hi: Double) -> Double {
    guard let v, v.isFinite else { return fallback }
    return Swift.min(hi, Swift.max(lo, v))
}

/// `nopt`-style read: numeric option value, else fallback.
func dcOptNum(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard input.options.values[key] != nil else { return fallback }
    return input.options.double(key, default: fallback).isFinite
        ? input.options.double(key, default: fallback) : fallback
}

/// `sopt`-style read: string option value, else fallback.
func dcOptStr(_ input: ToolInput, _ key: String, _ fallback: String) -> String {
    guard let v = input.options.values[key], case .string(let s) = v else { return fallback }
    return s
}

func dcOptBool(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    guard input.options.values[key] != nil else { return fallback }
    return input.options.bool(key, default: fallback)
}

/// Web `queryOf`: the query option, falling back to trimmed text input.
func dcQueryOf(_ input: ToolInput) -> String {
    let q = dcOptStr(input, "query", "")
    if !q.isEmpty { return q }
    return (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

func dcTextOutput(_ text: String, metadata: [String: MetadataValue] = [:],
                  kind: PreviewKind = .text) -> ToolOutput {
    ToolOutput(text: text, preview: PreviewPayload(kind: kind, text: text), metadata: metadata)
}

func dcTick(_ progress: ProgressSink, _ index: Int, _ total: Int, _ label: String?) async throws {
    if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
    if total > 200 && index % 250 == 0 {
        await progress.report(Double(index) / Double(total), label)
    }
}

/// JSON string literal with JS `JSON.stringify` escaping (non-ASCII kept raw).
func dcJSONString(_ s: String) -> String {
    var out = "\""
    for scalar in s.unicodeScalars {
        switch scalar.value {
        case 0x22: out += "\\\""
        case 0x5C: out += "\\\\"
        case 0x08: out += "\\b"
        case 0x0C: out += "\\f"
        case 0x0A: out += "\\n"
        case 0x0D: out += "\\r"
        case 0x09: out += "\\t"
        case 0..<0x20: out += String(format: "\\u%04x", scalar.value)
        default: out.unicodeScalars.append(scalar)
        }
    }
    out += "\""
    return out
}

func dcEscapeHTML(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
        .replacingOccurrences(of: "'", with: "&#39;")
}

/// Regex replace helper mirroring JS global replace operations.
func dcRegexReplace(_ pattern: String, _ replacement: String, in text: String,
                    options: NSRegularExpression.Options = []) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    return re.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
}
