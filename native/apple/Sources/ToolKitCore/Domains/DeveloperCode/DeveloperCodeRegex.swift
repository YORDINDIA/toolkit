import Foundation

// Regex support matrix (JS -> ICU via NSRegularExpression):
// - flags: g (scan all), i, m, s, u (accepted, ICU is Unicode), d (accepted, ignored)
// - unsupported, reported as invalidInput naming the construct: lookbehind
//   (?<= / (?<!, sticky flag y, unicodeSets flag v.
// - \p{...} / \P{...} property escapes are passed to ICU; when ICU rejects a
//   property it does not know, the error names the property escape.
// - JS replacement $n, $&, $$, $`, $', and $<name> are translated manually.

func dcRegexScanConstructs(_ slug: String, pattern: String) throws {
    // Scan outside character classes and escapes for lookbehind.
    let chars = Array(pattern)
    var i = 0
    var inClass = false
    while i < chars.count {
        let c = chars[i]
        if c == "\\" {
            i += 2
            continue
        }
        if c == "[" { inClass = true }
        if c == "]" { inClass = false }
        if !inClass && c == "(" && i + 2 < chars.count && chars[i + 1] == "?"
            && chars[i + 2] == "<" && i + 3 < chars.count
            && (chars[i + 3] == "=" || chars[i + 3] == "!") {
            throw dcInvalid(slug, "Unsupported regular expression construct: lookbehind \"(?<\(chars[i + 3])\" is not supported by the native regex engine.")
        }
        i += 1
    }
}

func dcMakeRegex(_ slug: String, pattern: String, flags: String) throws -> (regex: NSRegularExpression, flagString: String) {
    var cleaned = ""
    for c in flags where "dgimsuvy".contains(c) {
        if c == "y" {
            throw dcInvalid(slug, "Unsupported regular expression flag: sticky flag \"y\" is not supported by the native regex engine.")
        }
        if c == "v" {
            throw dcInvalid(slug, "Unsupported regular expression flag: unicodeSets flag \"v\" is not supported by the native regex engine.")
        }
        cleaned.append(c)
    }
    try dcRegexScanConstructs(slug, pattern: pattern)
    var options: NSRegularExpression.Options = []
    if cleaned.contains("i") { options.insert(.caseInsensitive) }
    if cleaned.contains("m") { options.insert(.anchorsMatchLines) }
    if cleaned.contains("s") { options.insert(.dotMatchesLineSeparators) }
    do {
        let re = try NSRegularExpression(pattern: pattern, options: options)
        return (re, cleaned)
    } catch {
        if pattern.contains("\\p{") || pattern.contains("\\P{") {
            let prop: String
            if let r = pattern.range(of: "\\p{"), let e = pattern[r.upperBound...].firstIndex(of: "}") {
                prop = String(pattern[r.upperBound..<e])
            } else {
                prop = "unknown"
            }
            throw dcInvalid(slug, "Unsupported regular expression construct: Unicode property escape \"\\p{\(prop)}\" is not supported by the native regex engine.")
        }
        throw dcInvalid(slug, "Invalid regular expression: \((error as NSError).localizedDescription)")
    }
}

/// Scans matches from `start`, advancing past empty matches like JS.
/// Returns matches with the search start for each (for empty-match advance).
func dcRegexFindAll(_ regex: NSRegularExpression, in text: String,
                    global: Bool) -> [NSTextCheckingResult] {
    var results: [NSTextCheckingResult] = []
    let nsText = text as NSString
    var searchStart = 0
    let total = nsText.length
    var guardCount = 0
    while searchStart <= total && guardCount < 10000 {
        guardCount += 1
        let range = NSRange(location: searchStart, length: total - searchStart)
        guard let m = regex.firstMatch(in: text, range: range) else { break }
        results.append(m)
        if !global { break }
        if m.range.length == 0 {
            searchStart = m.range.location + 1
        } else {
            searchStart = m.range.location + m.range.length
        }
    }
    return results
}

func dcGroupString(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String {
    guard index >= 0 && index < match.numberOfRanges else { return "" }
    let r = match.range(at: index)
    guard r.location != NSNotFound else { return "" }
    return (text as NSString).substring(with: r)
}

/// Group names in order (index 1...), nil for unnamed groups, parsed from
/// the pattern so `$<name>` replacement can resolve against ICU matches.
func dcRegexGroupNames(_ pattern: String) -> [String?] {
    var names: [String?] = []
    let chars = Array(pattern)
    var i = 0
    var inClass = false
    while i < chars.count {
        let c = chars[i]
        if c == "\\" { i += 2; continue }
        if c == "[" { inClass = true; i += 1; continue }
        if c == "]" { inClass = false; i += 1; continue }
        if !inClass && c == "(" {
            if i + 1 < chars.count && chars[i + 1] == "?" {
                // (?<name>...) (?P<name>...) (?'name'...) are capturing;
                // (?: (?= (?! (?> (?# are not.
                var j = i + 2
                var name = ""
                var isName = false
                if j < chars.count && chars[j] == "P" && j + 1 < chars.count && chars[j + 1] == "<" {
                    j += 2; isName = true
                } else if j < chars.count && chars[j] == "<" {
                    j += 1; isName = true
                } else if j < chars.count && chars[j] == "'" {
                    j += 1; isName = true
                }
                if isName {
                    let close: Character = chars[j - 1] == "'" ? "'" : ">"
                    while j < chars.count && chars[j] != close { name.append(chars[j]); j += 1 }
                    names.append(name)
                }
                i = j + 1
                continue
            }
            names.append(nil)
        }
        i += 1
    }
    return names
}

/// Expands a JS replacement template (`$n`, `$&`, `$$`, `` $` ``, `$'`,
/// `$<name>`) for one match.
func dcExpandReplacement(_ template: String, match: NSTextCheckingResult, in text: String,
                         groupNames: [String?] = []) -> String {
    let nsText = text as NSString
    var out = ""
    let chars = Array(template)
    var i = 0
    while i < chars.count {
        let c = chars[i]
        guard c == "$", i + 1 < chars.count else {
            out.append(c)
            i += 1
            continue
        }
        let next = chars[i + 1]
        if next == "$" {
            out.append("$")
            i += 2
            continue
        }
        if next == "&" {
            out += dcGroupString(match, 0, in: text)
            i += 2
            continue
        }
        if next == "`" {
            out += nsText.substring(to: match.range.location)
            i += 2
            continue
        }
        if next == "'" {
            let end = match.range.location + match.range.length
            out += nsText.substring(from: Swift.min(end, nsText.length))
            i += 2
            continue
        }
        if next == "<" {
            var j = i + 2
            var name = ""
            while j < chars.count && chars[j] != ">" {
                name.append(chars[j])
                j += 1
            }
            if j < chars.count {
                if let idx = groupNames.firstIndex(where: { $0 == name }) {
                    out += dcGroupString(match, idx + 1, in: text)
                }
                i = j + 1
                continue
            }
            out.append(c)
            i += 1
            continue
        }
        if next >= "0" && next <= "9" {
            // $n / $nn: two-digit when that group exists, else one-digit.
            var groupText: String? = nil
            var consumed = 2
            if i + 2 < chars.count && chars[i + 2] >= "0" && chars[i + 2] <= "9" {
                let two = Int(String([next, chars[i + 2]])) ?? -1
                if two >= 1 && two < match.numberOfRanges {
                    groupText = dcGroupString(match, two, in: text)
                    consumed = 3
                }
            }
            if groupText == nil {
                let one = Int(String(next)) ?? 0
                if one == 0 {
                    // JS: $0 is literal.
                    out.append("$0")
                    i += 2
                    continue
                }
                groupText = dcGroupString(match, one, in: text)
                consumed = 2
            }
            out += groupText ?? ""
            i += consumed
            continue
        }
        out.append(c)
        i += 1
    }
    return out
}

func dcRegexEscape(_ input: ToolInput) async throws -> ToolOutput {
    let text = try dcRequiredText(input)
    var out = ""
    for c in text {
        if ".*+?^${}()|[]\\".contains(c) { out.append("\\") }
        out.append(c)
    }
    return dcTextOutput(out)
}

func dcRegexLibrary(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let patterns: [(String, String, String, String)] = [
        ("email", "[\\p{L}\\p{N}._%+-]+@[\\p{L}\\p{N}.-]+\\.\\p{L}{2,}", "gu", "Email address"),
        ("url", "https?:\\/\\/[^\\s<>\"']+", "gi", "HTTP(S) URL"),
        ("ipv4", "\\b(?:\\d{1,3}\\.){3}\\d{1,3}\\b", "g", "IPv4 address"),
        ("date", "\\b\\d{4}-\\d{2}-\\d{2}\\b", "g", "ISO date"),
        ("hexColor", "#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})\\b", "g", "Hex colour"),
        ("semver", "\\bv?\\d+\\.\\d+\\.\\d+(?:-[\\w.-]+)?\\b", "g", "Semantic version"),
        ("slug", "^[a-z0-9]+(?:-[a-z0-9]+)*$", "", "URL slug"),
        ("hashtag", "#[\\p{L}\\p{N}_]+", "gu", "Hashtag"),
        ("uuid", "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}", "g", "UUID"),
    ]
    let query = dcQueryOf(input).lowercased()
    let filtered = patterns.filter {
        query.isEmpty || $0.0.lowercased().contains(query) || $0.3.lowercased().contains(query)
    }
    let selected = filtered.isEmpty ? patterns : filtered
    let text = selected.map { "\($0.0) (/\($0.1)/\($0.2)) — \($0.3)" }.joined(separator: "\n")
    return dcTextOutput(text, metadata: ["patterns": .number(Double(selected.count))])
}

func dcRegexTester(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let source = dcOptStr(input, "pattern", "")
    if source.isEmpty {
        throw dcInvalid(input.slug, "A regex pattern is required.")
    }
    let flags = dcOptStr(input, "flags", "g")
    let (re, cleanedFlags) = try dcMakeRegex(input.slug, pattern: source, flags: flags)
    let text = try dcRequiredText(input)
    let global = cleanedFlags.contains("g")
    let matches = dcRegexFindAll(re, in: text, global: global)
    for (idx, _) in matches.enumerated() {
        try await dcTick(progress, idx, Swift.max(matches.count, 1), "Matching")
    }
    let replacement = dcOptStr(input, "replacement", "")
    var replaced: String? = nil
    if !replacement.isEmpty {
        let nsText = text as NSString
        var result = ""
        var lastEnd = 0
        let toReplace = global ? matches : Array(matches.prefix(1))
        for m in toReplace {
            result += nsText.substring(with: NSRange(location: lastEnd, length: m.range.location - lastEnd))
            result += dcExpandReplacement(replacement, match: m, in: text,
                                          groupNames: dcRegexGroupNames(source))
            lastEnd = m.range.location + m.range.length
        }
        result += nsText.substring(from: lastEnd)
        replaced = result
    }
    let lines = matches.map { "\( $0.range.location ): \(dcGroupString($0, 0, in: text))" }
    let body = lines.isEmpty ? "No matches." : lines.joined(separator: "\n")
    var meta: [String: MetadataValue] = ["matches": .number(Double(matches.count))]
    if let replaced { meta["replaced"] = .string(replaced) }
    let previewText = replaced ?? matches.map { dcGroupString($0, 0, in: text) }.joined(separator: "\n")
    return ToolOutput(text: body,
                      preview: PreviewPayload(kind: .code, text: previewText),
                      metadata: meta)
}

func dcRegexExtractor(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let source = input.options.values["pattern"] != nil
        ? dcOptStr(input, "pattern", "") : "\\b\\w+\\b"
    let flags = input.options.values["flags"] != nil ? dcOptStr(input, "flags", "") : "g"
    let (re, cleaned) = try dcMakeRegex(input.slug, pattern: source, flags: flags)
    let text = try dcRequiredText(input)
    let global = cleaned.contains("g")
    let matches = dcRegexFindAll(re, in: text, global: global)
    let groupOpt = dcOptStr(input, "group", "0")
    let groupIndex = Int(groupOpt) ?? 0
    var extracted: [String] = []
    for (idx, m) in matches.enumerated() {
        try await dcTick(progress, idx, Swift.max(matches.count, 1), "Extracting")
        extracted.append(groupOpt == "0" ? dcGroupString(m, 0, in: text) : dcGroupString(m, groupIndex, in: text))
    }
    return dcTextOutput(extracted.joined(separator: "\n"),
                        metadata: ["matches": .number(Double(extracted.count))])
}

func dcRegexSplitter(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let source = dcOptStr(input, "pattern", "")
    if source.isEmpty {
        throw dcInvalid(input.slug, "A split pattern is required.")
    }
    let flags = dcOptStr(input, "flags", "")
    let (re, _) = try dcMakeRegex(input.slug, pattern: source, flags: flags)
    let text = try dcRequiredText(input)
    let nsText = text as NSString
    // JS String.split: a match emits a piece only when its end is past the
    // current piece start (empty matches at the piece start are skipped and
    // the search advances one code unit). Captures join the result array.
    var partsJSON: [String] = []
    var pieceStart = 0
    var searchStart = 0
    var guardCount = 0
    while searchStart <= nsText.length && guardCount < 10000 {
        guardCount += 1
        try await dcTick(progress, guardCount, 10000, "Splitting")
        let range = NSRange(location: searchStart, length: nsText.length - searchStart)
        guard let m = re.firstMatch(in: text, range: range) else { break }
        let matchEnd = m.range.location + m.range.length
        if matchEnd > pieceStart {
            partsJSON.append(dcJSONString(nsText.substring(with: NSRange(location: pieceStart, length: m.range.location - pieceStart))))
            for g in 1..<m.numberOfRanges {
                let r = m.range(at: g)
                if r.location == NSNotFound {
                    partsJSON.append("null")
                } else {
                    partsJSON.append(dcJSONString(nsText.substring(with: r)))
                }
            }
            pieceStart = matchEnd
        }
        searchStart = m.range.length == 0 ? matchEnd + 1 : matchEnd
    }
    partsJSON.append(dcJSONString(nsText.substring(from: pieceStart)))
    let textOut = "[\n  " + partsJSON.joined(separator: ",\n  ") + "\n]"
    return dcTextOutput(textOut, metadata: ["parts": .number(Double(partsJSON.count))])
}
