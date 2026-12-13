import Foundation

// MARK: - Cron

struct DcCronField {
    var raw: String
    var values: [Int]
}

func dcParseCron(_ slug: String, _ expression: String) throws -> [DcCronField] {
    let parts = expression.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    guard parts.count == 5 else {
        throw dcInvalid(slug, "Cron expression must have exactly five fields.")
    }
    let bounds: [(Int, Int)] = [(0, 59), (0, 23), (1, 31), (1, 12), (0, 7)]
    return try parts.enumerated().map { index, raw in
        let (low, high) = bounds[index]
        var set = Set<Int>()
        for part in raw.split(separator: ",", omittingEmptySubsequences: false) {
            var base = String(part)
            var step = 1
            if let slash = part.lastIndex(of: "/"), part[part.index(after: slash)...].allSatisfy({ $0 >= "0" && $0 <= "9" }),
               !part[part.index(after: slash)...].isEmpty {
                base = String(part[..<slash])
                step = Swift.max(1, Int(part[part.index(after: slash)...]) ?? 1)
            }
            let range: (Int, Int)
            if base == "*" {
                range = (low, high)
            } else if base.contains("-") {
                let nums = base.split(separator: "-", omittingEmptySubsequences: false)
                    .map { Double(String($0)) }
                guard nums.allSatisfy({ $0 != nil && $0!.isFinite }), nums.count == 2 else {
                    throw dcInvalid(slug, "Invalid cron field \"\(part)\".")
                }
                range = (Int(nums[0]!), Int(nums[1]!))
            } else {
                guard let n = Double(base), n.isFinite else {
                    throw dcInvalid(slug, "Invalid cron field \"\(part)\".")
                }
                range = (Int(n), Int(n))
            }
            var v = range.0
            while v <= range.1 {
                set.insert(v)
                v += step
            }
        }
        return DcCronField(raw: raw, values: set.sorted())
    }
}

func dcCron(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let expression = try dcRequiredText(input)
    let fields = try dcParseCron(input.slug, expression)
    let names = ["minute", "hour", "day of month", "month", "day of week"]
    let description = fields.enumerated().map { "\(names[$0.offset]): \($0.element.raw)" }
        .joined(separator: "\n")
    let count = Swift.max(1, Swift.min(20, Int(dcRound(dcOptNum(input, "count", 5)))))
    var calendar = Calendar(identifier: .gregorian)
    if let tzName = input.options.values["timeZone"]?.stringValue,
       let tz = TimeZone(identifier: tzName) {
        calendar.timeZone = tz
    } else {
        calendar.timeZone = TimeZone.current
    }
    // Calendar.date(bySetting:) rolls forward to the next match, so field
    // truncation goes through explicit components instead.
    func withComponents(_ date: Date, _ patch: (inout DateComponents) -> Void) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        patch(&comps)
        return calendar.date(from: comps) ?? date
    }
    func ceilToMinute(_ date: Date) -> Date {
        var result = withComponents(date) { $0.second = 0 }
        if calendar.component(.second, from: date) > 0 || calendar.component(.nanosecond, from: date) > 0 {
            result = calendar.date(byAdding: .minute, value: 1, to: result) ?? result
        }
        return result
    }
    var cursor: Date
    if let fromStr = input.options.values["from"]?.stringValue, !fromStr.isEmpty {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        if let d = iso.date(from: fromStr) ?? plain.date(from: fromStr) {
            cursor = ceilToMinute(d)
        } else {
            throw dcInvalid(input.slug, "Cannot parse \"from\" date \"\(fromStr)\".")
        }
    } else {
        cursor = ceilToMinute(Date())
    }
    let minuteVals = Set(fields[0].values), hourVals = Set(fields[1].values)
    let dayVals = Set(fields[2].values), monthVals = Set(fields[3].values)
    // Day-of-week is parsed and described but, as in the web implementation,
    // does not participate in matching.
    var runs: [Date] = []
    let isoOut = ISO8601DateFormatter()
    isoOut.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    isoOut.timeZone = TimeZone(secondsFromGMT: 0)
    var iterations = 0
    while iterations < 120000 && runs.count < count {
        iterations += 1
        try await dcTick(progress, iterations, 120000, "Computing runs")
        let comps = calendar.dateComponents([.minute, .hour, .day, .month, .year], from: cursor)
        if !monthVals.contains(comps.month ?? -1) {
            var next = calendar.date(from: DateComponents(year: comps.year, month: (comps.month ?? 1) + 1, day: 1)) ?? cursor
            if next <= cursor, let n = calendar.date(byAdding: .month, value: 1, to: cursor) { next = n }
            cursor = withComponents(next) { $0.hour = 0; $0.minute = 0; $0.second = 0 }
            continue
        }
        if !dayVals.contains(comps.day ?? -1) {
            let midnight = withComponents(cursor) { $0.hour = 0; $0.minute = 0; $0.second = 0 }
            cursor = calendar.date(byAdding: .day, value: 1, to: midnight) ?? cursor
            continue
        }
        if !hourVals.contains(comps.hour ?? -1) {
            let top = withComponents(cursor) { $0.minute = 0; $0.second = 0 }
            cursor = calendar.date(byAdding: .hour, value: 1, to: top) ?? cursor
            continue
        }
        if !minuteVals.contains(comps.minute ?? -1) {
            cursor = calendar.date(byAdding: .minute, value: 1, to: cursor) ?? cursor
            continue
        }
        runs.append(cursor)
        cursor = calendar.date(byAdding: .minute, value: 1, to: cursor) ?? cursor
    }
    let text = "\(description)\n\nNext runs:\n" + runs.map { isoOut.string(from: $0) }.joined(separator: "\n")
    return dcTextOutput(text, metadata: ["runs": .number(Double(runs.count))])
}

// MARK: - Diff (LCS over lines, web `visitLineDiff` semantics)

func dcDiff(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let left = try dcRequiredText(input)
    let right: String
    if let options = ["second", "compare", "right"].compactMap({ input.options.values[$0]?.stringValue }).first {
        right = options
    } else {
        throw dcInvalid(input.slug, "A second text is required. Supply it as the 'second' option or a handoff.")
    }
    try dcCheckLimit(input.slug, right)
    func toLines(_ s: String) -> [String] {
        s.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
    }
    let a = toLines(left), b = toLines(right)
    if a.count * b.count > 4_000_000 {
        throw dcInvalid(input.slug, "Diff input is too large (limit 4 million line pairs).")
    }
    var rows: [(type: String, text: String)] = []
    var prefix = 0
    while prefix < a.count && prefix < b.count && a[prefix] == b[prefix] {
        rows.append(("equal", a[prefix]))
        prefix += 1
    }
    let n = a.count - prefix, m = b.count - prefix
    var i = 0, j = 0
    if n > 0 && m > 0 {
        var dp = [[UInt32]](repeating: [UInt32](repeating: 0, count: m + 1), count: n + 1)
        for x in stride(from: n - 1, through: 0, by: -1) {
            try await dcTick(progress, x, n, "Diffing")
            for y in stride(from: m - 1, through: 0, by: -1) {
                if a[prefix + x] == b[prefix + y] {
                    dp[x][y] = dp[x + 1][y + 1] + 1
                } else {
                    dp[x][y] = Swift.max(dp[x + 1][y], dp[x][y + 1])
                }
            }
        }
        while i < n && j < m {
            if a[prefix + i] == b[prefix + j] {
                rows.append(("equal", a[prefix + i])); i += 1; j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                rows.append(("remove", a[prefix + i])); i += 1
            } else {
                rows.append(("add", b[prefix + j])); j += 1
            }
        }
    }
    while i < n { rows.append(("remove", a[prefix + i])); i += 1 }
    while j < m { rows.append(("add", b[prefix + j])); j += 1 }
    let mode = dcOptStr(input, "mode", "lines")
    let text: String
    if mode == "characters" {
        text = rows.map { "\($0.type == "add" ? "+" : $0.type == "remove" ? "-" : " ") \($0.text)" }
            .joined(separator: "\n")
    } else {
        text = rows.map { "\($0.type == "add" ? "+" : $0.type == "remove" ? "-" : " ") \($0.text)" }
            .joined(separator: "\n")
    }
    return ToolOutput(
        text: text,
        preview: PreviewPayload(kind: .diff, text: text),
        metadata: [
            "added": .number(Double(rows.filter { $0.type == "add" }.count)),
            "removed": .number(Double(rows.filter { $0.type == "remove" }.count)),
        ])
}

// MARK: - HTML / CSS formatting

func dcFormatMarkupHTML(_ value: String) -> String {
    let blockTags: Set<String> = ["p", "div", "section", "article", "header", "footer", "ul", "ol", "li",
                                  "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "table", "tr",
                                  "td", "th", "br", "hr", "span", "strong", "em", "a", "code", "img", "main",
                                  "nav", "aside"]
    let collapsed = dcRegexReplace(">\\s*<", "><", in: value) ?? value
    guard let re = try? NSRegularExpression(pattern: "<[^>]+>|[^<]+") else { return value }
    let tokens = re.matches(in: collapsed, range: NSRange(collapsed.startIndex..., in: collapsed))
        .map { String(collapsed[Range($0.range, in: collapsed)!]) }
    let voidTags: Set<String> = ["br", "hr", "img", "input", "meta", "link"]
    var indent = 0
    var lines: [String] = []
    for token in tokens {
        var name = ""
        if token.hasPrefix("<") {
            var idx = token.index(after: token.startIndex)
            if idx < token.endIndex && token[idx] == "/" { idx = token.index(after: idx) }
            var nameStr = ""
            while idx < token.endIndex {
                let c = token[idx]
                if (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9") || c == "_" || c == "-" {
                    nameStr.append(c)
                    idx = token.index(after: idx)
                } else { break }
            }
            // Web regex requires the name to start with a letter.
            if let f = nameStr.first, (f >= "a" && f <= "z") || (f >= "A" && f <= "Z") {
                name = nameStr.lowercased()
            }
        }
        let isClose = token.hasPrefix("</")
        if blockTags.contains(name) && isClose { indent = Swift.max(0, indent - 1) }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            lines.append(String(repeating: "  ", count: indent) + trimmed)
        }
        if blockTags.contains(name) && token.hasPrefix("<") && !isClose && !token.hasSuffix("/>")
            && !voidTags.contains(name) {
            indent += 1
        }
    }
    return lines.joined(separator: "\n")
}

func dcFormatMarkupCSS(_ value: String) -> String {
    var s = dcRegexReplace("\\s*([{}:;,])\\s*", "$1", in: value) ?? value
    s = s.replacingOccurrences(of: ";", with: ";\n")
    s = s.replacingOccurrences(of: "{", with: " {\n")
    s = s.replacingOccurrences(of: "}", with: "}\n")
    s = s.split(separator: "\n", omittingEmptySubsequences: false)
        .map { String($0).trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    s = dcRegexReplace("([^{])\\{", "$1 {", in: s) ?? s
    return s
}

func dcSanitizeHTML(_ html: String) -> String {
    var s = html
    func rep(_ pattern: String, _ tpl: String) {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
        s = re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: tpl)
    }
    // Patterns are dot-all via [\s\S] in the web source.
    rep("<(script|style|iframe|object|embed|link|meta|base|form|svg)\\b[^>]*>[\\s\\S]*?</\\1>", "")
    rep("</?(script|style|iframe|object|embed|link|meta|base|form|svg)\\b[^>]*/?>", "")
    rep("\\son[a-z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)", "")
    rep("(href|src|action)\\s*=\\s*(?:\"\\s*(?:javascript|data):[^\"]*\"|'\\s*(?:javascript|data):[^']*'|(?:javascript|data):[^\\s>]+)", "$1=\"#\"")
    rep("<!--[\\s\\S]*?-->", "")
    return s
}

func dcMinifyHTML(_ value: String) -> String {
    var s = dcSanitizeHTML(value)
    s = dcRegexReplace(">\\s+<", "><", in: s) ?? s
    s = dcRegexReplace("\\s{2,}", " ", in: s) ?? s
    s = dcRegexReplace(">\\s+", ">", in: s) ?? s
    s = dcRegexReplace("\\s+<", "<", in: s) ?? s
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

func dcMinifyCSS(_ value: String) -> String {
    // Split keeping comments and quoted strings; drop comments, preserve
    // strings verbatim, squeeze the rest (mirrors the web implementation).
    var result = ""
    var plain = ""
    let chars = Array(value)
    var i = 0
    func flushPlain() {
        var p = dcRegexReplace("\\s*([{}:;,>])\\s*", "$1", in: plain) ?? plain
        p = dcRegexReplace("\\s+", " ", in: p) ?? p
        result += p
        plain = ""
    }
    while i < chars.count {
        let c = chars[i]
        if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
            flushPlain()
            var j = i + 2
            while j + 1 < chars.count && !(chars[j] == "*" && chars[j + 1] == "/") { j += 1 }
            i = Swift.min(chars.count, j + 2)
            continue
        }
        if c == "\"" || c == "'" {
            flushPlain()
            var str = String(c)
            i += 1
            while i < chars.count {
                str.append(chars[i])
                if chars[i] == "\\" && i + 1 < chars.count {
                    str.append(chars[i + 1])
                    i += 2
                    continue
                }
                if chars[i] == c { i += 1; break }
                i += 1
            }
            result += str
            continue
        }
        plain.append(c)
        i += 1
    }
    flushPlain()
    return result.trimmingCharacters(in: .whitespacesAndNewlines)
}

func dcMarkup(_ input: ToolInput, kind: String, slug: String) async throws -> ToolOutput {
    let value = try dcRequiredText(input)
    let text: String
    let outKind: PreviewKind = .code
    switch kind {
    case "html": text = dcFormatMarkupHTML(value)
    case "html-minify": text = dcMinifyHTML(value)
    case "css": text = dcFormatMarkupCSS(value)
    default: text = dcMinifyCSS(value)
    }
    _ = slug
    return dcTextOutput(text, kind: outKind)
}

// MARK: - SQL minifier (web algorithm)

func dcSQLMinify(_ input: ToolInput) async throws -> ToolOutput {
    let sql = try dcRequiredText(input)
    // Tokenize strings and comments (kept verbatim), collapse the rest.
    var result = ""
    var plain = ""
    let chars = Array(sql)
    var i = 0
    func flushPlain() {
        result += dcRegexReplace("\\s+", " ", in: plain) ?? plain
        plain = ""
    }
    while i < chars.count {
        let c = chars[i]
        if c == "'" || c == "\"" {
            flushPlain()
            var str = String(c)
            i += 1
            while i < chars.count {
                str.append(chars[i])
                if chars[i] == c {
                    if i + 1 < chars.count && chars[i + 1] == c {
                        str.append(chars[i + 1]); i += 2; continue
                    }
                    i += 1; break
                }
                i += 1
            }
            result += str
            continue
        }
        if c == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
            flushPlain()
            var comment = ""
            while i < chars.count && chars[i] != "\n" {
                comment.append(chars[i]); i += 1
            }
            result += comment
            continue
        }
        if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
            flushPlain()
            var comment = "/*"
            i += 2
            while i < chars.count && !(chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/") {
                comment.append(chars[i]); i += 1
            }
            if i < chars.count { comment += "*/"; i += 2 }
            result += comment
            continue
        }
        plain.append(c)
        i += 1
    }
    flushPlain()
    let text = result.trimmingCharacters(in: .whitespacesAndNewlines)
    return dcTextOutput(text, kind: .code)
}
