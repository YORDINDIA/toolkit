import Foundation

public enum TextMarkdownPackage {
    public static func engines() -> [String: any ToolEngine] {
        var result: [String: any ToolEngine] = [:]
        for slug in TMTextData.mySlugs {
            result[slug] = TMEngine(slug: slug)
        }
        return result
    }
}

enum TMTextData {
    static let mySlugs: [String] = [
        "bold-text-generator", "bubble-text", "case-converter", "character-counter",
        "cursive-text-generator", "decrypt-text", "duplicate-word-finder", "encrypt-text",
        "extract-emails", "extract-hashtags", "extract-mentions", "extract-numbers",
        "extract-phone-numbers", "extract-urls", "fancy-text-generator", "fancy-to-plain-text",
        "find-replace", "html-to-markdown", "italic-text-generator", "line-counter",
        "line-numbers", "lorem-ipsum", "markdown-diff", "markdown-editor",
        "markdown-formatter", "markdown-link-extractor", "markdown-preview", "markdown-to-html",
        "markdown-toc", "paragraph-counter", "reading-time", "remove-duplicate-lines",
        "remove-empty-lines", "remove-extra-spaces", "repeated-phrase-finder", "reverse-lines",
        "sentence-counter", "shuffle-lines", "small-caps-text", "smart-quotes",
        "sort-lines", "strikethrough-text", "strip-html-tags", "text-analyzer",
        "text-cleaner", "text-diff", "text-redactor", "trim-whitespace",
        "upside-down-text", "word-counter",
    ]
    /// runTextAlias base id per slug (catalog `impl`), for slugs where it differs.
    static let aliasBase: [String: String] = [
        "word-counter": "text-analyzer", "character-counter": "text-analyzer",
        "reading-time": "text-analyzer", "duplicate-word-finder": "text-analyzer",
        "repeated-phrase-finder": "text-analyzer", "sentence-counter": "text-analyzer",
        "paragraph-counter": "text-analyzer", "line-counter": "text-analyzer",
        "markdown-preview": "markdown-editor", "markdown-to-html": "markdown-editor",
        "html-to-markdown": "markdown-editor", "markdown-toc": "markdown-editor",
        "markdown-formatter": "markdown-editor",
        "remove-duplicate-lines": "text-cleaner", "sort-lines": "text-cleaner",
        "reverse-lines": "text-cleaner", "remove-empty-lines": "text-cleaner",
        "line-numbers": "text-cleaner", "shuffle-lines": "text-cleaner",
        "trim-whitespace": "text-cleaner", "remove-extra-spaces": "text-cleaner",
        "extract-emails": "extract-urls", "extract-hashtags": "extract-urls",
        "extract-mentions": "extract-urls", "extract-numbers": "extract-urls",
        "extract-phone-numbers": "extract-urls", "markdown-link-extractor": "extract-urls",
        "text-diff": "diff-checker", "markdown-diff": "diff-checker",
        "bold-text-generator": "fancy-text-generator", "italic-text-generator": "fancy-text-generator",
        "cursive-text-generator": "fancy-text-generator", "strikethrough-text": "fancy-text-generator",
        "upside-down-text": "fancy-text-generator", "small-caps-text": "fancy-text-generator",
        "bubble-text": "fancy-text-generator", "fancy-to-plain-text": "fancy-text-generator",
    ]
    /// Ids present in web text T table that this package implements.
    static let implemented: Set<String> = Set(mySlugs).subtracting(["encrypt-text", "decrypt-text"])
    static let caseAlias: [String: String] = [
        "camel": "camel-case", "pascal": "pascal-case", "snake": "snake-case", "kebab": "kebab-case",
        "slug": "slug-generator", "constant": "constant-case", "dot": "dot-case", "path": "path-case",
        "lower": "lowercase", "upper": "uppercase", "title": "title-case", "sentence": "sentence-case",
    ]
    static let focusAlias: [String: String] = [
        "words": "word-counter", "characters": "character-counter", "reading": "reading-time",
        "duplicates": "duplicate-word-finder", "phrases": "repeated-phrase-finder",
        "sentences": "sentence-counter", "paragraphs": "paragraph-counter", "lines": "line-counter",
        "social": "social-character-counter",
    ]
    static let externalTargets: Set<String> = [
        "social-character-counter", "unicode-inspector", "whitespace-visualizer",
    ]
}

struct TMEngine: ToolEngine {
    let slug: String

    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if slug == "encrypt-text" || slug == "decrypt-text" {
            return try await TMCEngine.run(slug: slug, input: input, progress: progress)
        }
        // Web text-redactor treats missing text as "" and reports its own error.
        let text = slug == "text-redactor" ? (input.text ?? "") : try TM.requiredText(input, slug: slug)
        try TM.checkSize(text, slug: slug)
        let base = TMTextData.aliasBase[slug] ?? slug
        var target = base
        var forcedCaseStyle: String?
        for key in ["mode", "op", "kind", "case", "style", "focus"] {
            guard case .string(let value) = input.options.values[key] else { continue }
            let resolved: String?
            switch key {
            case "mode", "op", "kind":
                resolved = TMTextData.implemented.contains(value) ? value
                    : (TMTextData.externalTargets.contains(value) ? value : nil)
            case "case":
                if TMTextData.caseAlias[value] != nil {
                    resolved = "case-converter"
                    forcedCaseStyle = value
                } else { resolved = nil }
            case "style":
                resolved = TMTextData.implemented.contains(value) ? value : nil
            case "focus":
                resolved = TMTextData.focusAlias[value]
            default:
                resolved = nil
            }
            if let resolved, resolved != base {
                target = resolved
                break
            }
        }
        if TMTextData.externalTargets.contains(target) {
            throw EngineError.unsupported(slug: slug, reason: "This tool is handled by another native package.")
        }
        return try TMEngines.run(target: target, slug: slug, input: input, text: text,
                                 progress: progress, forcedCaseStyle: forcedCaseStyle)
    }
}

enum TM {
    static let limit = 10 * 1024 * 1024

    static func requiredText(_ input: ToolInput, slug: String) throws -> String {
        guard let text = input.text else {
            throw EngineError.invalidInput(slug: slug, message: "Text input is required.")
        }
        return text
    }

    static func checkSize(_ text: String, slug: String) throws {
        if text.utf8.count > limit {
            throw EngineError.tooLarge(slug: slug, message: "Text is too large (limit 10 MiB).")
        }
    }

    static func checkCancelled(_ progress: ProgressSink) throws {
        if progress.isCancelled { throw EngineError.cancelled }
    }

    // MARK: - options (web sopt/bopt/nopt semantics)

    static func sopt(_ options: OptionBag, _ key: String, _ fallback: String) -> String {
        if case .string(let v) = options.values[key] { return v }
        return fallback
    }

    static func bopt(_ options: OptionBag, _ key: String, _ fallback: Bool) -> Bool {
        switch options.values[key] {
        case .bool(let b): return b
        case .string(let s): return s == "true" || s == "1" || s == "yes"
        default: return fallback
        }
    }

    static func nopt(_ options: OptionBag, _ key: String, _ fallback: Double) -> Double {
        let raw: Double
        switch options.values[key] {
        case .number(let v): raw = v
        case .string(let s):
            if let v = Double(s) { raw = v } else { return fallback }
        default: return fallback
        }
        return raw.isFinite ? raw : fallback
    }

    static func toUint32(_ value: Double) -> UInt32 {
        guard value.isFinite else { return 0 }
        var v = value.truncatingRemainder(dividingBy: 4294967296.0)
        if v < 0 { v += 4294967296.0 }
        return UInt32(v)
    }

    // MARK: - JS string basics

    static func isJSWhitespace(_ scalar: UnicodeScalar) -> Bool {
        LocalTool.jsWhitespace.contains(scalar)
    }

    static func jsTrim(_ s: String) -> String {
        var scalars = s.unicodeScalars[...]
        while let first = scalars.first, isJSWhitespace(first) { scalars = scalars.dropFirst() }
        while let last = scalars.last, isJSWhitespace(last) { scalars = scalars.dropLast() }
        return String(scalars)
    }

    static func jsTrimEnd(_ s: String) -> String {
        var scalars = s.unicodeScalars[...]
        while let last = scalars.last, isJSWhitespace(last) { scalars = scalars.dropLast() }
        return String(scalars)
    }

    /// JS split(/\r?\n/)
    static func toLines(_ s: String) -> [String] {
        var parts = s.components(separatedBy: "\n")
        if parts.count > 1 {
            for i in 0..<(parts.count - 1) where parts[i].hasSuffix("\r") {
                parts[i].removeLast()
            }
        }
        return parts
    }

    static func fromLines(_ lines: [String]) -> String { lines.joined(separator: "\n") }

    static func utf16Length(_ s: String) -> Int { s.utf16.count }

    static func jsNumber(_ v: Double) -> String {
        if v == 0 { return "0" }
        if v.isFinite, v.truncatingRemainder(dividingBy: 1) == 0, abs(v) < 1e15 {
            return String(Int64(v))
        }
        return String(v)
    }

    static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    static func round2(_ v: Double) -> Double { jsRound(v * 100) / 100 }

    // MARK: - word tokenising (/\p{L}[\p{L}\p{N}'’-]*/gu)

    static func isLetter(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
            return true
        default: return false
        }
    }

    static func isNumberScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .decimalNumber, .letterNumber, .otherNumber: return true
        default: return false
        }
    }

    static func wordTokens(_ text: String, includeNumbers: Bool, progress: ProgressSink? = nil) throws -> [String] {
        var words: [String] = []
        var current = ""
        var inWord = false
        var ticks = 0
        func finish() {
            if inWord { words.append(current); current = ""; inWord = false }
        }
        for scalar in text.unicodeScalars {
            ticks += 1
            if ticks % 8192 == 0, let progress { try checkCancelled(progress) }
            if isLetter(scalar) {
                current.unicodeScalars.append(scalar); inWord = true
            } else if includeNumbers && isNumberScalar(scalar) {
                if inWord { current.unicodeScalars.append(scalar) }
            } else if scalar.value == 0x27 || scalar.value == 0x2019 || scalar.value == 0x2D {
                if inWord { current.unicodeScalars.append(scalar) }
            } else {
                finish()
            }
        }
        finish()
        return words
    }

    // MARK: - regex helpers

    static func regex(_ pattern: String, options: NSRegularExpression.Options = []) throws -> NSRegularExpression {
        try NSRegularExpression(pattern: pattern, options: options)
    }

    static func fullMatches(of re: NSRegularExpression, in text: String) -> [String] {
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 0))
        }
    }

    static func uniquePreserveOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items where seen.insert(item).inserted { out.append(item) }
        return out
    }

    /// JS String.replace with $ substitution ($$, $&, $`, $', $n, $<name>).
    /// Returns replaced string and total match count (global count).
    static func jsReplace(_ text: String, regex re: NSRegularExpression, global: Bool,
                          replacement: String, pattern: String) -> (String, Int) {
        let ns = text as NSString
        let all = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        let total = all.count
        let applicable = global ? all : Array(all.prefix(1))
        if applicable.isEmpty { return (text, total) }
        let namedGroups = namedGroupNames(pattern)
        var result = ""
        var cursor = 0
        for match in applicable {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += expandReplacement(replacement, text: text, ns: ns, match: match, namedGroups: namedGroups)
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        return (result, total)
    }

    private static func namedGroupNames(_ pattern: String) -> [String: Int] {
        var names: [String: Int] = [:]
        var groupIndex = 0
        var i = pattern.startIndex
        let end = pattern.endIndex
        var previous: Character?
        while i < end {
            let ch = pattern[i]
            if ch == "\\" {
                i = pattern.index(i, offsetBy: 2, limitedBy: end) ?? end
                previous = nil
                continue
            }
            if ch == "(" {
                let next = pattern.index(after: i)
                if next < end, pattern[next] == "?" {
                    let third = pattern.index(next, offsetBy: 1, limitedBy: end)
                    if let third, pattern[third] == "<" {
                        let nameStart = pattern.index(after: third)
                        var j = nameStart
                        while j < end, pattern[j] != ">" { j = pattern.index(after: j) }
                        if j < end {
                            let name = String(pattern[nameStart..<j])
                            if !name.hasPrefix("="), !name.hasPrefix("!") {
                                groupIndex += 1
                                names[name] = groupIndex
                            }
                        }
                    }
                } else {
                    groupIndex += 1
                }
            }
            _ = previous
            previous = ch
            i = pattern.index(after: i)
        }
        return names
    }

    private static func expandReplacement(_ replacement: String, text: String, ns: NSString,
                                          match: NSTextCheckingResult,
                                          namedGroups: [String: Int]) -> String {
        func group(_ index: Int) -> String {
            guard index >= 0, index < match.numberOfRanges else { return "" }
            let r = match.range(at: index)
            guard r.location != NSNotFound else { return "" }
            return ns.substring(with: r)
        }
        let groupCount = match.numberOfRanges - 1
        var out = ""
        var i = replacement.startIndex
        let end = replacement.endIndex
        while i < end {
            let ch = replacement[i]
            let next = replacement.index(after: i)
            guard ch == "$", next < end else {
                out.append(ch); i = next; continue
            }
            let nch = replacement[next]
            switch nch {
            case "$":
                out.append("$"); i = replacement.index(after: next)
            case "&":
                out += group(0); i = replacement.index(after: next)
            case "`":
                out += ns.substring(to: match.range.location); i = replacement.index(after: next)
            case "'":
                let after = match.range.location + match.range.length
                out += ns.substring(from: after); i = replacement.index(after: next)
            case "<":
                if namedGroups.isEmpty {
                    out.append("$"); i = next
                } else {
                    var j = replacement.index(after: next)
                    var name = ""
                    while j < end, replacement[j] != ">" { name.append(replacement[j]); j = replacement.index(after: j) }
                    if j < end, let idx = namedGroups[name] {
                        out += group(idx); i = replacement.index(after: j)
                    } else {
                        out.append("$"); i = next
                    }
                }
            case "0"..."9":
                let d1 = Int(String(nch))!
                let afterNext = replacement.index(after: next)
                if afterNext < end, ("0"..."9").contains(replacement[afterNext]) {
                    let d2 = Int(String(replacement[afterNext]))!
                    let nn = d1 * 10 + d2
                    if nn >= 1, nn <= groupCount {
                        out += group(nn); i = replacement.index(after: afterNext)
                    } else if d1 >= 1, d1 <= groupCount {
                        out += group(d1); i = afterNext
                    } else {
                        out.append("$"); i = next
                    }
                } else if d1 >= 1, d1 <= groupCount {
                    out += group(d1); i = afterNext
                } else {
                    out.append("$"); i = next
                }
            default:
                out.append("$"); i = next
            }
        }
        return out
    }

    /// JS split on regex without capture groups (patterns used here have none).
    static func regexSplit(_ text: String, regex re: NSRegularExpression) -> [String] {
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        var cursor = 0
        for m in matches {
            parts.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            cursor = m.range.location + m.range.length
        }
        parts.append(ns.substring(from: cursor))
        return parts
    }

    // MARK: - sentence / paragraph splitting

    /// JS split(/[.!?]+(?:\s|$)/) — separator consumes one whitespace scalar.
    static func sentencePieces(_ text: String) -> [String] {
        let scalars = Array(text.unicodeScalars)
        var pieces: [String] = []
        var pieceStart = 0
        var index = 0
        func slice(_ from: Int, _ to: Int) -> String {
            String(String.UnicodeScalarView(scalars[from..<to]))
        }
        while index < scalars.count {
            let v = scalars[index].value
            if v == 0x2E || v == 0x21 || v == 0x3F {
                var runEnd = index
                while runEnd < scalars.count {
                    let w = scalars[runEnd].value
                    if w == 0x2E || w == 0x21 || w == 0x3F { runEnd += 1 } else { break }
                }
                if runEnd == scalars.count {
                    pieces.append(slice(pieceStart, index))
                    pieceStart = runEnd
                    index = runEnd
                } else if isJSWhitespace(scalars[runEnd]) {
                    pieces.append(slice(pieceStart, index))
                    pieceStart = runEnd + 1
                    index = runEnd + 1
                } else {
                    index = runEnd
                }
            } else {
                index += 1
            }
        }
        if pieceStart < scalars.count {
            pieces.append(slice(pieceStart, scalars.count))
        } else if pieceStart == scalars.count, !pieces.isEmpty || text.isEmpty {
            pieces.append("")
        }
        return pieces
    }

    static func paragraphs(_ text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "\\n\\s*\\n") else { return [] }
        return regexSplit(text, regex: re).filter { !jsTrim($0).isEmpty }
    }

    static func sentences(_ text: String) -> [String] {
        sentencePieces(text).filter { !jsTrim($0).isEmpty }
    }

    // MARK: - collation (Intl.Collator / localeCompare approximation)

    static func collatorCompare(_ a: String, _ b: String, numeric: Bool, caseInsensitive: Bool) -> Int {
        func folded(_ s: String) -> String {
            var t = s
            if caseInsensitive { t = t.lowercased() }
            // sensitivity "base" also ignores accents.
            if caseInsensitive {
                let decomposed = t.decomposedStringWithCanonicalMapping
                t = String(decomposed.unicodeScalars.filter {
                    $0.properties.generalCategory != .nonspacingMark
                        && $0.properties.generalCategory != .spacingMark
                        && $0.properties.generalCategory != .enclosingMark
                })
            }
            return t
        }
        let fa = folded(a), fb = folded(b)
        if numeric {
            let cmp = naturalCompare(fa, fb)
            if cmp != 0 { return cmp }
        } else if fa != fb {
            return fa < fb ? -1 : 1
        }
        return 0
    }

    static func naturalCompare(_ a: String, _ b: String) -> Int {
        let sa = Array(a.unicodeScalars), sb = Array(b.unicodeScalars)
        func isDigit(_ s: UnicodeScalar) -> Bool { s.value >= 48 && s.value <= 57 }
        var i = 0, j = 0
        while i < sa.count, j < sb.count {
            if isDigit(sa[i]), isDigit(sb[j]) {
                var ea = i, eb = j
                while ea < sa.count, isDigit(sa[ea]) { ea += 1 }
                while eb < sb.count, isDigit(sb[eb]) { eb += 1 }
                let na = sa[i..<ea].drop { $0.value == 48 }
                let nb = sb[j..<eb].drop { $0.value == 48 }
                if na.count != nb.count { return na.count < nb.count ? -1 : 1 }
                for k in 0..<na.count where na[na.startIndex + k] != nb[nb.startIndex + k] {
                    return na[na.startIndex + k] < nb[nb.startIndex + k] ? -1 : 1
                }
                i = ea; j = eb
            } else {
                if sa[i] != sb[j] { return sa[i] < sb[j] ? -1 : 1 }
                i += 1; j += 1
            }
        }
        if i < sa.count { return 1 }
        if j < sb.count { return -1 }
        return 0
    }

    /// Stable sort by comparator returning <0/0/>0.
    static func stableSorted<T>(_ items: [T], by compare: (T, T) -> Int) -> [T] {
        items.enumerated().sorted { lhs, rhs in
            let c = compare(lhs.element, rhs.element)
            return c != 0 ? c < 0 : lhs.offset < rhs.offset
        }.map(\.element)
    }

    // MARK: - LCG (1664525 / 1013904223)

    struct LCG {
        var seed: UInt32
        mutating func next() -> Double {
            seed = seed &* 1664525 &+ 1013904223
            return Double(seed) / 4294967296.0
        }
    }
}

// MARK: - JS-compatible JSON writer

enum TMJSONValue {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([TMJSONValue])
    case object([(String, TMJSONValue)])
}

enum TMJSON {
    static func stringify(_ value: TMJSONValue) -> String {
        var out = ""
        write(value, indent: 0, into: &out)
        return out
    }

    private static func write(_ value: TMJSONValue, indent: Int, into out: inout String) {
        switch value {
        case .string(let s): out += escape(s)
        case .number(let n): out += TM.jsNumber(n)
        case .bool(let b): out += b ? "true" : "false"
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            out += "[\n"
            let pad = String(repeating: " ", count: (indent + 1) * 2)
            for (idx, item) in items.enumerated() {
                out += pad
                write(item, indent: indent + 1, into: &out)
                out += idx < items.count - 1 ? ",\n" : "\n"
            }
            out += String(repeating: " ", count: indent * 2) + "]"
        case .object(let pairs):
            if pairs.isEmpty { out += "{}"; return }
            out += "{\n"
            let pad = String(repeating: " ", count: (indent + 1) * 2)
            for (idx, pair) in pairs.enumerated() {
                out += pad + escape(pair.0) + ": "
                write(pair.1, indent: indent + 1, into: &out)
                out += idx < pairs.count - 1 ? ",\n" : "\n"
            }
            out += String(repeating: " ", count: indent * 2) + "}"
        }
    }

    static func escape(_ s: String) -> String {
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
            case 0..<0x20:
                let hex = String(scalar.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }
}
