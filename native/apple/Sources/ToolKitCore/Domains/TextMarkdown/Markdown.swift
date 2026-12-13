import Foundation

enum TMMD {
    // MARK: - HTML helpers (web sanitizeHtml / escapeHtml)

    static func escapeHTML(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x26: out += "&amp;"
            case 0x3C: out += "&lt;"
            case 0x3E: out += "&gt;"
            case 0x22: out += "&quot;"
            case 0x27: out += "&#39;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func escapeText(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x26: out += "&amp;"
            case 0x3C: out += "&lt;"
            case 0x3E: out += "&gt;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func escapeAttrHref(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x20: out += "%20"
            case 0x26: out += "&amp;"
            case 0x3C: out += "&lt;"
            case 0x3E: out += "&gt;"
            case 0x22: out += "&quot;"
            case 0x27: out += "&#39;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func replaceTemplate(_ text: String, pattern: String,
                                options: NSRegularExpression.Options = [],
                                template: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        return re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                           withTemplate: template)
    }

    static func replaceGroups(_ text: String, pattern: String,
                              options: NSRegularExpression.Options = [],
                              transform: (NSTextCheckingResult, NSString) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var out = ""
        var cursor = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            out += transform(m, ns)
            cursor = m.range.location + m.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    static func groupText(_ m: NSTextCheckingResult, _ index: Int, _ ns: NSString) -> String {
        guard index < m.numberOfRanges else { return "" }
        let r = m.range(at: index)
        guard r.location != NSNotFound else { return "" }
        return ns.substring(with: r)
    }

    static func sanitizeHTML(_ html: String) -> String {
        var s = html
        s = replaceTemplate(s, pattern: "<(script|style|iframe|object|embed|link|meta|base|form|svg)\\b[^>]*>[\\s\\S]*?</\\1>",
                            options: [.caseInsensitive], template: "")
        s = replaceTemplate(s, pattern: "</?(script|style|iframe|object|embed|link|meta|base|form|svg)\\b[^>]*/?>",
                            options: [.caseInsensitive], template: "")
        s = replaceTemplate(s, pattern: "\\son[a-z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)",
                            options: [.caseInsensitive], template: "")
        s = replaceTemplate(s, pattern: "(href|src|action)\\s*=\\s*(?:\"\\s*(?:javascript|data):[^\"]*\"|'\\s*(?:javascript|data):[^']*'|(?:javascript|data):[^\\s>]+)",
                            options: [.caseInsensitive], template: "$1=\"#\"")
        s = replaceTemplate(s, pattern: "<!--[\\s\\S]*?-->", template: "")
        return s
    }

    // MARK: - strip-html-tags / html-to-markdown

    static func stripHTMLTags(_ text: String, slug: String) throws -> String {
        var s = sanitizeHTML(text)
        s = replaceTemplate(s, pattern: "<[^>]+>", template: "")
        s = replaceTemplate(s, pattern: "&(?:nbsp|#160);", options: [.caseInsensitive], template: " ")
        s = replaceTemplate(s, pattern: "&amp;", options: [.caseInsensitive], template: "&")
        s = replaceTemplate(s, pattern: "&lt;", options: [.caseInsensitive], template: "<")
        s = replaceTemplate(s, pattern: "&gt;", options: [.caseInsensitive], template: ">")
        s = replaceTemplate(s, pattern: "&quot;", options: [.caseInsensitive], template: "\"")
        s = try replaceGroupsThrowing(s, pattern: "&#(\\d+);", slug: slug) { m, ns in
            let digits = groupText(m, 1, ns)
            guard let value = Double(digits) else {
                throw EngineError.invalidInput(slug: slug, message: "Invalid code point: \(digits).")
            }
            guard value.isFinite, value <= 0x10FFFF else {
                throw EngineError.invalidInput(slug: slug,
                    message: "Invalid code point: \(value.isFinite ? TM.jsNumber(value) : "Infinity").")
            }
            let cp = Int(value)
            if let scalar = UnicodeScalar(cp) { return String(scalar) }
            return "\u{FFFD}"
        }
        s = replaceTemplate(s, pattern: "[ \t]{2,}", template: " ")
        s = replaceTemplate(s, pattern: "\\n{3,}", template: "\n\n")
        return TM.jsTrim(s)
    }

    static func replaceGroupsThrowing(_ text: String, pattern: String, slug: String,
                                      transform: (NSTextCheckingResult, NSString) throws -> String) throws -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var out = ""
        var cursor = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            out += try transform(m, ns)
            cursor = m.range.location + m.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    static func htmlToMarkdown(_ text: String) -> String {
        var s = sanitizeHTML(text)
        s = replaceGroups(s, pattern: "<h([1-6])[^>]*>([\\s\\S]*?)</h\\1>", options: [.caseInsensitive]) { m, ns in
            let level = groupText(m, 1, ns)
            let count = Int(level) ?? 1
            return String(repeating: "#", count: count) + " " + groupText(m, 2, ns) + "\n\n"
        }
        s = replaceGroups(s, pattern: "<(strong|b)[^>]*>([\\s\\S]*?)</\\1>", options: [.caseInsensitive]) { m, ns in
            "**" + groupText(m, 2, ns) + "**"
        }
        s = replaceGroups(s, pattern: "<(em|i)[^>]*>([\\s\\S]*?)</\\1>", options: [.caseInsensitive]) { m, ns in
            "*" + groupText(m, 2, ns) + "*"
        }
        s = replaceGroups(s, pattern: "<a[^>]*href=\"([^\"]*)\"[^>]*>([\\s\\S]*?)</a>", options: [.caseInsensitive]) { m, ns in
            "[" + groupText(m, 2, ns) + "](" + groupText(m, 1, ns) + ")"
        }
        s = replaceGroups(s, pattern: "<img[^>]*src=\"([^\"]*)\"[^>]*alt=\"([^\"]*)\"[^>]*>", options: [.caseInsensitive]) { m, ns in
            "![" + groupText(m, 2, ns) + "](" + groupText(m, 1, ns) + ")"
        }
        s = replaceGroups(s, pattern: "<li[^>]*>([\\s\\S]*?)</li>", options: [.caseInsensitive]) { m, ns in
            "- " + groupText(m, 1, ns) + "\n"
        }
        s = replaceTemplate(s, pattern: "</?(ul|ol|p|div|br|blockquote|pre|code|tr)[^>]*>",
                            options: [.caseInsensitive], template: "\n")
        s = replaceTemplate(s, pattern: "<[^>]+>", template: "")
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        s = s.replacingOccurrences(of: "&lt;", with: "<")
        s = s.replacingOccurrences(of: "&gt;", with: ">")
        s = s.replacingOccurrences(of: "&quot;", with: "\"")
        s = replaceTemplate(s, pattern: "\\n{3,}", template: "\n\n")
        return TM.jsTrim(s)
    }

    // MARK: - markdown-formatter / toc / link-extractor

    static func isFenceLine(_ line: String) -> Bool {
        var t = line
        var spaces = 0
        while t.first == " ", spaces < 4 { t.removeFirst(); spaces += 1 }
        return t.hasPrefix("```") || t.hasPrefix("~~~")
    }

    static func markdownFormatter(_ text: String, progress: ProgressSink) throws -> String {
        let lines = TM.toLines(text)
        var inFence = false
        var formatted: [String] = []
        formatted.reserveCapacity(lines.count)
        for (i, line) in lines.enumerated() {
            if i % 512 == 0 { try TM.checkCancelled(progress) }
            if Self.isFenceLine(line) {
                inFence.toggle()
                formatted.append(TM.jsTrimEnd(line))
                continue
            }
            if inFence { formatted.append(line); continue }
            var out = replaceTemplate(line, pattern: "^\\s*(#{1,6})([^#\\s])", template: "$1 $2")
            out = replaceTemplate(out, pattern: "^\\s*[-*+](?!\\s)", template: "- ")
            out = replaceTemplate(out, pattern: "^\\s*(\\d+)\\.(?!\\s)", template: "$1. ")
            formatted.append(TM.jsTrimEnd(out))
        }
        var joined = TM.fromLines(formatted)
        joined = replaceTemplate(joined, pattern: "\\n{4,}", template: "\n\n\n")
        return TM.jsTrim(joined) + "\n"
    }

    static func githubAnchor(_ heading: String, used: inout [String: Int]) -> String {
        var kept = ""
        for scalar in TM.jsTrim(heading.lowercased()).unicodeScalars
        where TM.isLetter(scalar) || TM.isNumberScalar(scalar) || scalar.value == 0x20 || scalar.value == 0x2D {
            kept.unicodeScalars.append(scalar)
        }
        var base = kept.replacingOccurrences(of: " ", with: "-")
        base = replaceTemplate(base, pattern: "-+", template: "-")
        let count = used[base] ?? 0
        used[base] = count + 1
        return count > 0 ? "\(base)-\(count)" : base
    }

    static func markdownTOC(_ text: String, progress: ProgressSink) throws -> String {
        let lines = TM.toLines(text)
        var used: [String: Int] = [:]
        var entries: [(Int, String, String)] = []
        var inFence = false
        guard let headingRe = try? NSRegularExpression(pattern: "^(#{1,6})\\s+(.+?)\\s*#*\\s*$") else { return "" }
        for (i, line) in lines.enumerated() {
            if i % 512 == 0 { try TM.checkCancelled(progress) }
            if Self.isFenceLine(line) { inFence.toggle(); continue }
            if inFence { continue }
            let ns = line as NSString
            guard let m = headingRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let level = groupText(m, 1, ns).count
            let title = groupText(m, 2, ns)
            entries.append((level, title, githubAnchor(title, used: &used)))
        }
        return entries.map { "\(String(repeating: "  ", count: $0.0 - 1))- [\($0.1)](#\($0.2))" }
            .joined(separator: "\n")
    }

    static func markdownLinkExtractor(_ text: String) -> TMJSONValue {
        var links: [(String, String, String)] = []
        func collect(pattern: String, options: NSRegularExpression.Options, kind: @escaping (NSTextCheckingResult, NSString) -> (String, String, String)?) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let item = kind(m, ns) { links.append(item) }
            }
        }
        collect(pattern: "(!?)\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+\"[^\"]*\")?\\)", options: []) { m, ns in
            (groupText(m, 1, ns) == "!" ? "image" : "link", groupText(m, 2, ns), groupText(m, 3, ns))
        }
        collect(pattern: "^\\s*\\[([^\\]]+)\\]:\\s*(\\S+)", options: [.anchorsMatchLines]) { m, ns in
            ("reference", groupText(m, 1, ns), groupText(m, 2, ns))
        }
        collect(pattern: "<(https?://[^>]+)>", options: []) { m, ns in
            let url = groupText(m, 1, ns)
            return ("autolink", url, url)
        }
        return .array(links.map { .object([("kind", .string($0.0)), ("label", .string($0.1)), ("url", .string($0.2))]) })
    }

    // MARK: - rendering entry

    static func renderMarkdown(_ md: String, slug: String, progress: ProgressSink) throws -> ToolOutput {
        let html = sanitizeHTML(try MDBlockParser(markdown: md, progress: progress).parse())
        var out = ToolOutput(text: html, preview: PreviewPayload(kind: .html, text: html, html: html))
        out.metadata = [
            "characters": .number(Double(TM.utf16Length(md))),
            "lines": .number(Double(TM.toLines(md).count)),
        ]
        _ = slug
        return out
    }
}
