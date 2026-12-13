import Foundation

enum TMEngines {
    static func run(target: String, slug: String, input: ToolInput, text: String,
                    progress: ProgressSink, forcedCaseStyle: String?) throws -> ToolOutput {
        let options = input.options
        switch target {
        case "word-counter":
            return .text(LocalTool.countWords(text))
        case "character-counter":
            return .text(LocalTool.countCharacters(text))
        case "line-counter":
            return .text(LocalTool.processLines(text, removeEmpty: false))
        case "remove-empty-lines":
            let result = LocalTool.processLines(text, removeEmpty: true)
            var out = ToolOutput.text(result)
            let count = result.isEmpty ? 0 : result.components(separatedBy: "\n").count
            out.metadata = ["lines": .number(Double(count))]
            return out
        case "text-analyzer":
            return try textAnalyzer(text, progress: progress)
        case "reading-time":
            let words = try TM.wordTokens(text, includeNumbers: true, progress: progress).count
            let wpm = max(1, TM.nopt(options, "wpm", 200))
            let spm = max(1, TM.nopt(options, "spm", 130))
            let reading = TM.round2(Double(words) / wpm)
            let speaking = TM.round2(Double(words) / spm)
            var out = ToolOutput.text("Reading: \(TM.jsNumber(reading)) min\nSpeaking: \(TM.jsNumber(speaking)) min")
            out.metadata = ["words": .number(Double(words)), "readingMinutes": .number(reading),
                            "speakingMinutes": .number(speaking)]
            return out
        case "sentence-counter":
            let sentences = TM.sentences(text).count
            let words = try TM.wordTokens(text, includeNumbers: true, progress: progress).count
            let avg = sentences > 0 ? TM.round2(Double(words) / Double(sentences)) : 0
            var out = ToolOutput.text("Sentences: \(sentences)\nAverage words per sentence: \(TM.jsNumber(avg))")
            out.metadata = ["sentences": .number(Double(sentences)), "words": .number(Double(words)),
                            "averageWordsPerSentence": .number(avg)]
            return out
        case "paragraph-counter":
            let paragraphs = TM.paragraphs(text)
            var detailLines: [String] = []
            for (index, para) in paragraphs.enumerated() {
                if index % 256 == 0 { try TM.checkCancelled(progress) }
                let words = try TM.wordTokens(para, includeNumbers: true, progress: progress).count
                let chars = TM.utf16Length(TM.jsTrim(para))
                detailLines.append("Paragraph \(index + 1): \(words) words, \(chars) characters")
            }
            var out = ToolOutput.text("Paragraphs: \(paragraphs.count)\n" + detailLines.joined(separator: "\n"))
            out.metadata = ["paragraphs": .number(Double(paragraphs.count))]
            return out
        case "duplicate-word-finder":
            return try duplicateWordFinder(text, progress: progress)
        case "repeated-phrase-finder":
            return try repeatedPhraseFinder(text, options: options, progress: progress)
        case "case-converter":
            return try caseConverter(text, slug: slug, options: options,
                                     forcedStyle: forcedCaseStyle, progress: progress)
        case "lorem-ipsum":
            return try loremIpsum(options: options, progress: progress)
        case "find-replace":
            return try findReplace(text, slug: slug, options: options, progress: progress)
        case "text-diff", "markdown-diff":
            return try doDiff(text, slug: slug, options: options, progress: progress)
        case "extract-urls":
            return extractURLs(text, progress: progress)
        case "extract-emails":
            return extract(text, pattern: "[\\p{L}\\p{N}._%+-]+@[\\p{L}\\p{N}.-]+\\.[\\p{L}]{2,}", progress: progress)
        case "extract-hashtags":
            return extract(text, pattern: "#[\\p{L}\\p{N}_]+", progress: progress)
        case "extract-mentions":
            return extract(text, pattern: "@[\\p{L}\\p{N}_]+", progress: progress)
        case "extract-numbers":
            return extract(text, pattern: "-?\\b\\d+(?:\\.\\d+)?(?:e[+-]?\\d+)?\\b",
                           options: [.caseInsensitive], progress: progress)
        case "extract-phone-numbers":
            return extract(text, pattern: "(?:\\+?\\d{1,3}[\\s.-]?)?(?:\\(\\d{2,4}\\)[\\s.-]?)?\\d{3,4}[\\s.-]\\d{3,4}(?:[\\s.-]\\d{2,4})?",
                           progress: progress)
        case "markdown-editor", "markdown-preview", "markdown-to-html":
            return try TMMD.renderMarkdown(text, slug: slug, progress: progress)
        case "html-to-markdown":
            return .text(TMMD.htmlToMarkdown(text))
        case "markdown-toc":
            let toc = try TMMD.markdownTOC(text, progress: progress)
            var out = ToolOutput.text(toc)
            out.metadata = ["headings": .number(Double(toc.isEmpty ? 0 : toc.components(separatedBy: "\n").count))]
            return out
        case "markdown-link-extractor":
            let json = TMJSON.stringify(TMMD.markdownLinkExtractor(text))
            var out = ToolOutput.text(json)
            if case .array(let items) = TMMD.markdownLinkExtractor(text) {
                out.metadata = ["count": .number(Double(items.count))]
            }
            return out
        case "markdown-formatter":
            return .text(try TMMD.markdownFormatter(text, progress: progress))
        case "strip-html-tags":
            return .text(try TMMD.stripHTMLTags(text, slug: slug))
        case "smart-quotes":
            return .text(smartQuotes(text))
        case "text-cleaner":
            return try textCleaner(text, options: options, progress: progress)
        case "remove-duplicate-lines":
            return try removeDuplicateLines(text, options: options, progress: progress)
        case "sort-lines":
            return sortLines(text, options: options)
        case "reverse-lines":
            return .text(TM.fromLines(TM.toLines(text).reversed()))
        case "shuffle-lines":
            return try shuffleLines(text, options: options, progress: progress)
        case "trim-whitespace":
            return try trimWhitespace(text, options: options, progress: progress)
        case "remove-extra-spaces":
            return .text(removeExtraSpaces(text))
        case "line-numbers":
            return lineNumbers(text, options: options)
        case "text-redactor":
            return try textRedactor(text, slug: slug, options: options, progress: progress)
        case "fancy-text-generator":
            return fancyGenerator(text, options: options)
        case "fancy-to-plain-text":
            return .text(TMFancy.toPlain(text))
        case "bold-text-generator", "italic-text-generator", "cursive-text-generator",
             "strikethrough-text", "upside-down-text", "small-caps-text", "bubble-text":
            let style = TMFancy.slugStyles[target] ?? "bold"
            return .text(TMFancy.apply(text, style: style))
        default:
            throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    // MARK: analyzer family

    static func textAnalyzer(_ text: String, progress: ProgressSink) throws -> ToolOutput {
        let words = try TM.wordTokens(text, includeNumbers: true, progress: progress)
        let lines = TM.toLines(text)
        let charactersNoSpaces = text.unicodeScalars.reduce(0) { sum, scalar in
            TM.isJSWhitespace(scalar) ? sum : sum + (scalar.value > 0xFFFF ? 2 : 1)
        }
        let sentences = TM.sentences(text).count
        let paragraphs = TM.paragraphs(text).count
        let unique = Set(words.map { $0.lowercased() }).count
        let avgWordLength = words.isEmpty ? 0
            : TM.round2(Double(words.reduce(0) { $0 + TM.utf16Length($1) }) / Double(words.count))
        let data: TMJSONValue = .object([
            ("characters", .number(Double(TM.utf16Length(text)))),
            ("charactersNoSpaces", .number(Double(charactersNoSpaces))),
            ("bytes", .number(Double(text.utf8.count))),
            ("words", .number(Double(words.count))),
            ("uniqueWords", .number(Double(unique))),
            ("sentences", .number(Double(sentences))),
            ("paragraphs", .number(Double(paragraphs))),
            ("lines", .number(Double(lines.count))),
            ("blankLines", .number(Double(lines.filter { TM.jsTrim($0).isEmpty }.count))),
            ("readingMinutes", .number(TM.round2(Double(words.count) / 200))),
            ("speakingMinutes", .number(TM.round2(Double(words.count) / 130))),
            ("averageWordLength", .number(avgWordLength)),
        ])
        let rendered = TMJSON.stringify(data)
        var out = ToolOutput.text(rendered)
        out.metadata = ["words": .number(Double(words.count)),
                        "characters": .number(Double(TM.utf16Length(text)))]
        return out
    }

    static func duplicateWordFinder(_ text: String, progress: ProgressSink) throws -> ToolOutput {
        let words = try TM.wordTokens(text.lowercased(), includeNumbers: false, progress: progress)
        var order: [String] = []
        var counts: [String: Int] = [:]
        var doubles: [String] = []
        var doublesSeen = Set<String>()
        for (index, word) in words.enumerated() {
            if index % 4096 == 0, index > 0 { try TM.checkCancelled(progress) }
            if counts[word] == nil { order.append(word) }
            counts[word, default: 0] += 1
            if index > 0, words[index - 1] == word, doublesSeen.insert(word).inserted {
                doubles.append(word)
            }
        }
        let repeatedEntries = order.filter { (counts[$0] ?? 0) > 1 }
        let repeated = TM.stableSorted(repeatedEntries) { a, b in
            (counts[b] ?? 0) - (counts[a] ?? 0)
        }.map { "\($0): \(counts[$0] ?? 0)" }
        let rendered = "Repeated words\n\(repeated.joined(separator: "\n").isEmpty ? "none" : repeated.joined(separator: "\n"))\n\nImmediate doubles\n\(doubles.joined(separator: ", ").isEmpty ? "none" : doubles.joined(separator: ", "))"
        var out = ToolOutput.text(rendered)
        out.metadata = ["repeated": .number(Double(repeated.count)), "doubles": .number(Double(doubles.count))]
        return out
    }

    static func repeatedPhraseFinder(_ text: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let nDouble = max(2, min(12, TM.nopt(options, "n", 3)))
        let n = Int(nDouble)
        let words = try TM.wordTokens(text.lowercased(), includeNumbers: false, progress: progress)
        var order: [String] = []
        var counts: [String: Int] = [:]
        if words.count >= n {
            for i in 0...(words.count - n) {
                if i % 4096 == 0, i > 0 { try TM.checkCancelled(progress) }
                let phrase = words[i..<(i + n)].joined(separator: " ")
                if counts[phrase] == nil { order.append(phrase) }
                counts[phrase, default: 0] += 1
            }
        }
        let repeatedPhrases = order.filter { (counts[$0] ?? 0) > 1 }
        let sorted = Array(TM.stableSorted(repeatedPhrases) { a, b in
            (counts[b] ?? 0) - (counts[a] ?? 0)
        }.prefix(200))
        let rendered = sorted.map { "\($0): \(counts[$0] ?? 0)" }.joined(separator: "\n")
        var out = ToolOutput.text(rendered.isEmpty ? "No repeated phrases." : rendered)
        out.metadata = ["count": .number(Double(sorted.count))]
        return out
    }

    // MARK: case converter

    static func caseWords(_ value: String) -> [String] {
        func isUpper(_ s: UnicodeScalar) -> Bool { s.value >= 65 && s.value <= 90 }
        func isLower(_ s: UnicodeScalar) -> Bool { s.value >= 97 && s.value <= 122 }
        func isDigit(_ s: UnicodeScalar) -> Bool { s.value >= 48 && s.value <= 57 }
        let scalars = Array(value.unicodeScalars)
        var words: [String] = []
        var current: [UnicodeScalar] = []
        func flush() {
            if !current.isEmpty {
                words.append(String(String.UnicodeScalarView(current)))
                current = []
            }
        }
        for (i, scalar) in scalars.enumerated() {
            guard isUpper(scalar) || isLower(scalar) || isDigit(scalar) else {
                flush(); continue
            }
            if let prev = current.last, isUpper(scalar) {
                let prevBoundary = isLower(prev) || isDigit(prev)
                var nextIsLower = false
                if i + 1 < scalars.count {
                    let nxt = scalars[i + 1]
                    nextIsLower = isLower(nxt)
                }
                if prevBoundary || (isUpper(prev) && nextIsLower) { flush() }
            }
            current.append(scalar)
        }
        flush()
        return words
    }

    static func toCase(_ value: String, style: String, separator: String = "-") -> String {
        let words = caseWords(value).map { $0.lowercased() }
        guard !words.isEmpty else { return "" }
        func cap(_ word: String) -> String {
            guard let first = word.first else { return word }
            return String(first).uppercased() + String(word.dropFirst())
        }
        switch style {
        case "camel": return words[0] + words.dropFirst().map(cap).joined()
        case "pascal": return words.map(cap).joined()
        case "snake": return words.joined(separator: "_")
        case "kebab": return words.joined(separator: "-")
        case "constant": return words.joined(separator: "_").uppercased()
        case "dot": return words.joined(separator: ".")
        case "path": return words.joined(separator: "/")
        case "lower": return value.lowercased()
        case "upper": return value.uppercased()
        case "title": return words.map(cap).joined(separator: " ")
        case "sentence":
            let s = words.joined(separator: " ")
            guard let first = s.first else { return s }
            return String(first).uppercased() + String(s.dropFirst())
        case "slug":
            let joined = words.joined(separator: separator.isEmpty ? "-" : separator)
            let kept = joined.unicodeScalars.filter {
                ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122)
                    || ($0.value >= 48 && $0.value <= 57)
                    || $0.value == 0x2E || $0.value == 0x5F || $0.value == 0x7E || $0.value == 0x2D
            }
            return String(String.UnicodeScalarView(kept)).lowercased()
        default:
            return ""
        }
    }

    static func caseConverter(_ text: String, slug: String, options: OptionBag,
                              forcedStyle: String?, progress: ProgressSink) throws -> ToolOutput {
        let knownStyles = ["camel", "pascal", "snake", "kebab", "constant", "dot", "path",
                           "lower", "upper", "title", "sentence", "slug"]
        let caseMapKeys: [String: String] = [
            "camel-case": "camel", "pascal-case": "pascal", "snake-case": "snake",
            "kebab-case": "kebab", "constant-case": "constant", "dot-case": "dot",
            "path-case": "path", "lowercase": "lower", "uppercase": "upper",
            "title-case": "title", "sentence-case": "sentence", "slug-generator": "slug",
        ]
        let requested = forcedStyle ?? TM.sopt(options, "target", "lower")
        let style: String
        if knownStyles.contains(requested) {
            style = requested
        } else if let mapped = caseMapKeys[requested] {
            style = mapped
        } else {
            throw EngineError.invalidInput(slug: slug, message: "Unknown case style \"\(requested)\".")
        }
        try TM.checkCancelled(progress)
        return .text(toCase(text, style: style, separator: TM.sopt(options, "separator", "-")))
    }

    // MARK: lorem ipsum

    static func loremIpsum(options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let unit = TM.sopt(options, "unit", "paragraphs")
        let count = max(1, min(100, TM.nopt(options, "count", 3)))
        let bank = "lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat duis aute irure in reprehenderit voluptate velit esse cillum eu fugiat nulla pariatur excepteur sint occaecat cupidatat non proident sunt culpa qui officia deserunt mollit anim id est laborum"
            .split(separator: " ").map(String.init)
        var rng = TM.LCG(seed: TM.toUint32(TM.nopt(options, "seed", 42)))
        func pickWord() -> String { bank[Int(rng.next() * Double(bank.count))] }
        func sentence(_ n: Int) -> String {
            // Web keeps only the uppercased initial of the first word.
            let words = (0..<n).map { _ in pickWord() }
            return String(words[0].first!).uppercased()
                + words[1...].joined(separator: " ") + "."
        }
        var result: [String] = []
        var index = 0
        while Double(index) < count {
            try TM.checkCancelled(progress)
            if unit == "words" {
                result.append(pickWord())
            } else if unit == "sentences" {
                result.append(sentence(6 + Int(rng.next() * 10)))
            } else {
                result.append((0..<(3 + Int(rng.next() * 4))).map { _ in sentence(6 + Int(rng.next() * 10)) }
                    .joined(separator: " "))
            }
            index += 1
        }
        let joined = unit == "words" ? result.joined(separator: " ")
            : result.joined(separator: unit == "sentences" ? " " : "\n\n")
        return .text(joined)
    }

    // MARK: find / replace

    static func findReplace(_ text: String, slug: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let search = TM.sopt(options, "search", "")
        guard !search.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "A non-empty 'search' option is required.")
        }
        let replacement = TM.sopt(options, "replace", "")
        let useRegex = TM.bopt(options, "regex", false)
        let flags = TM.sopt(options, "flags", "g").filter { "gimsuy".contains($0) }
        let pattern: String
        if useRegex {
            pattern = search
        } else {
            var escaped = ""
            for scalar in search.unicodeScalars {
                if [0x2E, 0x2A, 0x2B, 0x3F, 0x5E, 0x24, 0x7B, 0x7D, 0x28, 0x29, 0x7C, 0x5B, 0x5D, 0x5C].contains(scalar.value) { escaped.append("\\") }
                escaped.unicodeScalars.append(scalar)
            }
            pattern = escaped
        }
        var nsOptions: NSRegularExpression.Options = []
        if flags.contains("i") { nsOptions.insert(.caseInsensitive) }
        if flags.contains("m") { nsOptions.insert(.anchorsMatchLines) }
        if flags.contains("s") { nsOptions.insert(.dotMatchesLineSeparators) }
        let re: NSRegularExpression
        do {
            re = try NSRegularExpression(pattern: pattern, options: nsOptions)
        } catch {
            throw EngineError.invalidInput(slug: slug,
                message: "Invalid search pattern: \(error.localizedDescription)")
        }
        try TM.checkCancelled(progress)
        let (replaced, total) = TM.jsReplace(text, regex: re, global: flags.contains("g"),
                                             replacement: replacement, pattern: pattern)
        var out = ToolOutput.text(replaced)
        out.metadata = ["replacements": .number(Double(total))]
        return out
    }

    // MARK: diff

    struct DiffRow { let type: String; let text: String }

    static func diffRows(left: String, right: String, slug: String, progress: ProgressSink) throws -> [DiffRow] {
        let a = TM.toLines(left)
        let b = TM.toLines(right)
        if a.count * b.count > 4_000_000 {
            throw EngineError.invalidInput(slug: slug,
                message: "Diff input is too large (limit 4 million line pairs).")
        }
        var rows: [DiffRow] = []
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] {
            rows.append(DiffRow(type: "equal", text: a[prefix]))
            prefix += 1
        }
        let n = a.count - prefix
        let m = b.count - prefix
        var i = 0, j = 0
        if n > 0, m > 0 {
            var dp = [[UInt32]](repeating: [UInt32](repeating: 0, count: m + 1), count: n + 1)
            for x in stride(from: n - 1, through: 0, by: -1) {
                if x % 64 == 0 { try TM.checkCancelled(progress) }
                for y in stride(from: m - 1, through: 0, by: -1) {
                    dp[x][y] = a[prefix + x] == b[prefix + y] ? dp[x + 1][y + 1] + 1 : max(dp[x + 1][y], dp[x][y + 1])
                }
            }
            while i < n, j < m {
                if a[prefix + i] == b[prefix + j] {
                    rows.append(DiffRow(type: "equal", text: a[prefix + i])); i += 1; j += 1
                } else if dp[i + 1][j] >= dp[i][j + 1] {
                    rows.append(DiffRow(type: "remove", text: a[prefix + i])); i += 1
                } else {
                    rows.append(DiffRow(type: "add", text: b[prefix + j])); j += 1
                }
            }
        }
        while i < n { rows.append(DiffRow(type: "remove", text: a[prefix + i])); i += 1 }
        while j < m { rows.append(DiffRow(type: "add", text: b[prefix + j])); j += 1 }
        return rows
    }

    static func secondText(options: OptionBag, slug: String) throws -> String {
        for key in ["second", "compare", "right"] {
            if case .string(let value) = options.values[key] { return value }
        }
        throw EngineError.invalidInput(slug: slug,
            message: "A second text is required. Supply it as the 'second' option or a handoff.")
    }

    static func doDiff(_ text: String, slug: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let right = try secondText(options: options, slug: slug)
        let rows = try diffRows(left: text, right: right, slug: slug, progress: progress)
        let context = max(0, Int(TM.nopt(options, "context", 3)))
        var selected = rows
        if context > 0 {
            var keep = Set<Int>()
            for (index, row) in rows.enumerated() where row.type != "equal" {
                for k in max(0, index - context)...min(rows.count - 1, index + context) { keep.insert(k) }
            }
            selected = rows.enumerated().filter { keep.contains($0.offset) }.map(\.element)
        }
        let rendered = selected.map { "\($0.type == "add" ? "+" : $0.type == "remove" ? "-" : " ") \($0.text)" }
            .joined(separator: "\n")
        var out = ToolOutput(text: rendered, preview: PreviewPayload(kind: .diff, text: rendered))
        out.metadata = [
            "added": .number(Double(rows.filter { $0.type == "add" }.count)),
            "removed": .number(Double(rows.filter { $0.type == "remove" }.count)),
        ]
        return out
    }

    // MARK: extractors

    static func extract(_ text: String, pattern: String,
                        options: NSRegularExpression.Options = [],
                        progress: ProgressSink) -> ToolOutput {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else {
            return .text("")
        }
        let unique = TM.uniquePreserveOrder(TM.fullMatches(of: re, in: text))
        var out = ToolOutput.text(unique.joined(separator: "\n"))
        out.metadata = ["count": .number(Double(unique.count))]
        return out
    }

    static func extractURLs(_ text: String, progress: ProgressSink) -> ToolOutput {
        guard let re = try? NSRegularExpression(pattern: "https?://[^\\s<>\"')\\]]+|www\\.[^\\s<>\"')\\]]+",
                                                options: [.caseInsensitive]) else { return .text("") }
        let matches = TM.fullMatches(of: re, in: text).map { url -> String in
            var trimmed = url
            while let last = trimmed.last, ".,;:!?".contains(last) { trimmed.removeLast() }
            return trimmed
        }
        let unique = TM.uniquePreserveOrder(matches)
        var out = ToolOutput.text(unique.joined(separator: "\n"))
        out.metadata = ["count": .number(Double(unique.count))]
        return out
    }

    // MARK: cleaner family

    static func scalarCompare(_ a: String, _ b: String) -> Int {
        let sa = Array(a.unicodeScalars), sb = Array(b.unicodeScalars)
        let n = min(sa.count, sb.count)
        for i in 0..<n where sa[i] != sb[i] { return sa[i] < sb[i] ? -1 : 1 }
        if sa.count == sb.count { return 0 }
        return sa.count < sb.count ? -1 : 1
    }

    static func defaultLocaleCompare(_ a: String, _ b: String) -> Int {
        let la = a.lowercased(), lb = b.lowercased()
        if la != lb { return scalarCompare(la, lb) }
        return scalarCompare(a, b)
    }

    static func sortLines(_ text: String, options: OptionBag) -> ToolOutput {
        let mode = TM.sopt(options, "mode", "alphabetical")
        let descending = TM.bopt(options, "descending", false)
        let ignoreCase = TM.bopt(options, "ignoreCase", true)
        let lines = TM.toLines(text)
        let sorted = TM.stableSorted(lines) { a, b in
            var cmp: Int
            if mode == "length" {
                cmp = TM.utf16Length(a) - TM.utf16Length(b)
            } else {
                cmp = TM.collatorCompare(a, b, numeric: mode == "natural", caseInsensitive: ignoreCase)
                if cmp == 0 { cmp = defaultLocaleCompare(a, b) }
            }
            return descending ? -cmp : cmp
        }
        return .text(TM.fromLines(sorted))
    }

    static func removeDuplicateLines(_ text: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let lines = TM.toLines(text)
        let ignoreCase = TM.bopt(options, "ignoreCase", false)
        let keepLast = TM.bopt(options, "keepLast", false)
        var seen = Set<String>()
        var kept: [String] = []
        for (index, line) in lines.enumerated() {
            if index % 512 == 0, index > 0 { try TM.checkCancelled(progress) }
            let key = ignoreCase ? line.lowercased() : line
            if seen.insert(key).inserted {
                kept.append(line)
            } else if keepLast {
                if let at = kept.firstIndex(where: { (ignoreCase ? $0.lowercased() : $0) == key }) {
                    kept[at] = line
                }
            }
        }
        var out = ToolOutput.text(TM.fromLines(kept))
        out.metadata = ["removed": .number(Double(lines.count - kept.count))]
        return out
    }

    static func shuffleLines(_ text: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        var lines = TM.toLines(text)
        let seed: UInt32
        if options.values["seed"] != nil {
            seed = TM.toUint32(TM.nopt(options, "seed", 0))
        } else {
            seed = UInt32(bitPattern: Int32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000)))
        }
        var rng = TM.LCG(seed: seed)
        if lines.count > 1 {
            for idx in stride(from: lines.count - 1, through: 1, by: -1) {
                if idx % 512 == 0 { try TM.checkCancelled(progress) }
                let j = Int(rng.next() * Double(idx + 1))
                lines.swapAt(idx, j)
            }
        }
        var out = ToolOutput.text(TM.fromLines(lines))
        out.metadata = ["seed": .number(Double(seed))]
        return out
    }

    static func trimWhitespace(_ text: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        let all = TM.bopt(options, "all", false)
        let lines = TM.toLines(text)
        var result: [String] = []
        result.reserveCapacity(lines.count)
        for (index, line) in lines.enumerated() {
            if index % 512 == 0, index > 0 { try TM.checkCancelled(progress) }
            if all {
                var collapsed = ""
                var in_WS = false
                for scalar in line.unicodeScalars {
                    if TM.isJSWhitespace(scalar) {
                        if !in_WS { collapsed.append(" ") }
                        in_WS = true
                    } else {
                        collapsed.unicodeScalars.append(scalar); in_WS = false
                    }
                }
                result.append(TM.jsTrim(collapsed))
            } else {
                var scalars = line.unicodeScalars[...]
                while let f = scalars.first, f.value == 0x20 || f.value == 0x09 { scalars = scalars.dropFirst() }
                while let l = scalars.last, l.value == 0x20 || l.value == 0x09 { scalars = scalars.dropLast() }
                result.append(String(scalars))
            }
        }
        return .text(TM.fromLines(result))
    }

    static func collapseSpaceTabRuns(_ s: String, minRun: Int) -> String {
        var out = ""
        var run: [UnicodeScalar] = []
        func flush() {
            if run.count >= minRun {
                out.append(" ")
            } else {
                for scalar in run { out.unicodeScalars.append(scalar) }
            }
            run = []
        }
        for scalar in s.unicodeScalars {
            if scalar.value == 0x20 || scalar.value == 0x09 { run.append(scalar) }
            else { flush(); out.unicodeScalars.append(scalar) }
        }
        flush()
        return out
    }

    static func removeExtraSpaces(_ text: String) -> String {
        let collapsed = collapseSpaceTabRuns(text, minRun: 2)
        let parts = collapsed.components(separatedBy: "\n")
        return parts.map { TM.jsTrim($0) }.joined(separator: "\n")
    }

    static func textCleaner(_ text: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        var lines = TM.toLines(text)
        if TM.bopt(options, "trim", true) { lines = lines.map(TM.jsTrim) }
        if TM.bopt(options, "removeEmptyLines", true) { lines = lines.filter { TM.utf16Length($0) > 0 } }
        if TM.bopt(options, "collapseSpaces", true) {
            lines = lines.map { collapseSpaceTabRuns($0, minRun: 1) }
        }
        if TM.bopt(options, "dedupe", false) {
            lines = TM.uniquePreserveOrder(lines)
        }
        let sort = TM.sopt(options, "sort", "none")
        if sort != "none" {
            try TM.checkCancelled(progress)
            let caseInsensitive = TM.bopt(options, "caseInsensitive", true)
            lines = TM.stableSorted(lines) { a, b in
                if sort == "length" { return TM.utf16Length(a) - TM.utf16Length(b) }
                if caseInsensitive {
                    var cmp = TM.collatorCompare(a, b, numeric: false, caseInsensitive: true)
                    if cmp == 0 { cmp = defaultLocaleCompare(a, b) }
                    return cmp
                }
                return defaultLocaleCompare(a, b)
            }
        }
        var out = ToolOutput.text(TM.fromLines(lines) + (TM.bopt(options, "finalNewline", false) ? "\n" : ""))
        out.metadata = ["lines": .number(Double(lines.count))]
        return out
    }

    static func lineNumbers(_ text: String, options: OptionBag) -> ToolOutput {
        let lines = TM.toLines(text)
        let mode = TM.sopt(options, "mode", "add")
        if mode == "remove" {
            guard let re = try? NSRegularExpression(pattern: "^\\s*\\d+[\\s:.)|-]+\\s*") else {
                return .text(TM.fromLines(lines))
            }
            return .text(TM.fromLines(lines.map {
                TM.jsReplace($0, regex: re, global: false, replacement: "", pattern: "^\\s*\\d+[\\s:.)|-]+\\s*").0
            }))
        }
        let start = TM.nopt(options, "start", 1)
        let separator = TM.sopt(options, "separator", ": ")
        let width = TM.utf16Length(TM.jsNumber(start + Double(lines.count - 1)))
        let padded = TM.bopt(options, "pad", true)
        let result = lines.enumerated().map { index, line -> String in
            var number = TM.jsNumber(start + Double(index))
            if padded {
                let missing = width - TM.utf16Length(number)
                if missing > 0 { number = String(repeating: " ", count: missing) + number }
            }
            return number + separator + line
        }
        return .text(TM.fromLines(result))
    }

    // MARK: redactor / smart quotes / fancy

    static func textRedactor(_ text: String, slug: String, options: OptionBag, progress: ProgressSink) throws -> ToolOutput {
        // Port of src/features/security/text-redactor.ts + helpers/redact-text.ts.
        guard !TM.jsTrim(text).isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Paste some text to redact.")
        }
        let allRuleIds = ["email", "phone", "card", "ssn", "ip", "url", "date"]
        let selected: [String]
        switch options.values["rules"] {
        case .list(let values):
            selected = values
        case .string(let value):
            selected = value.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "," })
                .map(String.init)
        default:
            selected = allRuleIds
        }
        let marker = options.values["marker"]?.stringValue ?? "[REDACTED]"
        let customTermsRaw: [String]
        switch options.values["customTerms"] {
        case .string(let value):
            customTermsRaw = value.split(whereSeparator: { $0 == "\n" || $0 == ";" || $0 == "," })
                .map { TM.jsTrim(String($0)) }.filter { !$0.isEmpty }
        case .list(let values):
            customTermsRaw = values
        default:
            customTermsRaw = []
        }
        let rules: [(String, String, NSRegularExpression.Options)] = [
            ("email", "\\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}\\b", [.caseInsensitive]),
            ("phone", "(?:\\+?\\d[\\d\\s().-]{7,}\\d)", []),
            ("card", "\\b(?:\\d[ -]?){13,19}\\b", []),
            ("ssn", "\\b\\d{3}-\\d{2}-\\d{4}\\b", []),
            ("ip", "\\b(?:\\d{1,3}\\.){3}\\d{1,3}\\b", []),
            ("url", "https?://[^\\s<>\"']+", [.caseInsensitive]),
            ("date", "\\b\\d{4}-\\d{2}-\\d{2}\\b", []),
        ]
        var result = text
        var totalReplacements = 0
        for (id, pattern, patternOptions) in rules where selected.contains(id) {
            guard let re = try? NSRegularExpression(pattern: pattern, options: patternOptions) else { continue }
            let replaced = TM.jsReplace(result, regex: re, global: true,
                                        replacement: literalReplacementTemplate(marker), pattern: pattern)
            totalReplacements += replaced.1
            result = replaced.0
        }
        let terms = TM.stableSorted(customTermsRaw.map(TM.jsTrim).filter { !$0.isEmpty }) {
            TM.utf16Length($1) - TM.utf16Length($0)
        }
        for term in terms {
            var escaped = ""
            for scalar in term.unicodeScalars {
                if [0x2E, 0x2A, 0x2B, 0x3F, 0x5E, 0x24, 0x7B, 0x7D, 0x28, 0x29, 0x7C, 0x5B, 0x5D, 0x5C].contains(scalar.value) {
                    escaped.append("\\")
                }
                escaped.unicodeScalars.append(scalar)
            }
            guard let re = try? NSRegularExpression(pattern: escaped, options: [.caseInsensitive]) else { continue }
            let replaced = TM.jsReplace(result, regex: re, global: true,
                                        replacement: literalReplacementTemplate(marker), pattern: escaped)
            totalReplacements += replaced.1
            result = replaced.0
        }
        try TM.checkCancelled(progress)
        var out = ToolOutput.text(result)
        out.metadata = ["characters": .number(Double(TM.utf16Length(result))),
                        "replacements": .number(Double(totalReplacements))]
        out.notice = "Redaction replaces characters in the output text. The original input is not retained."
        return out
    }

    /// Web replaces via a function returning the marker, so $ sequences stay literal.
    static func literalReplacementTemplate(_ marker: String) -> String {
        marker.replacingOccurrences(of: "$", with: "$$")
    }

    static func smartQuotes(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x2018, 0x2019, 0x201A, 0x201B: out.append("'")
            case 0x201C, 0x201D, 0x201E, 0x201F: out.append("\"")
            case 0x2013, 0x2014: out.append("-")
            case 0x2026: out += "..."
            case 0x00A0: out.append(" ")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    static func fancyGenerator(_ text: String, options: OptionBag) -> ToolOutput {
        let requested = TM.sopt(options, "style", "bold")
        let style = TMFancy.isKnownStyle(requested) ? requested : "bold"
        if TM.bopt(options, "all", false) {
            let lines = TMFancy.styleOrder.map { "\($0): \(TMFancy.apply(text, style: $0))" }
            return .text(lines.joined(separator: "\n"))
        }
        return .text(TMFancy.apply(text, style: style))
    }
}
