import Foundation

// MARK: - Web helper semantics (src/features/utilities/helpers/core.ts)

func bsNum(_ o: OptionBag, _ key: String, _ fallback: Double) -> Double {
    guard let v = o.values[key]?.doubleValue, v.isFinite else { return fallback }
    return v
}

func bsStr(_ o: OptionBag, _ key: String, _ fallback: String) -> String {
    guard let v = o.values[key] else { return fallback }
    switch v {
    case .string(let s): return s
    case .number(let n):
        if n == floor(n) && abs(n) < 9.0e15 { return String(Int64(n)) }
        return String(n)
    case .bool(let b): return b ? "true" : "false"
    case .list(let items): return items.joined(separator: ", ")
    }
}

func bsBool(_ o: OptionBag, _ key: String, _ fallback: Bool) -> Bool {
    guard let v = o.values[key] else { return fallback }
    switch v {
    case .bool(let b): return b
    case .number(let n): return n != 0
    case .string(let s): return s == "true" || s == "1" || s == "yes"
    case .list: return fallback
    }
}

/// JS `Math.round((v + Number.EPSILON) * scale) / scale` (half toward +infinity).
func bsRound(_ value: Double, _ digits: Int = 6) -> Double {
    guard value.isFinite else { return value }
    let scale = pow(10.0, Double(max(0, min(12, digits))))
    let x = (value + Double.ulpOfOne) * scale
    return (x + 0.5).rounded(.down) / scale
}

/// JS `Number(value.toFixed(8)).toString()`.
func bsDisplay(_ value: Double) -> String {
    if value.isNaN { return "NaN" }
    if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
    if value == 0 { return "0" }
    var s = String(format: "%.8f", value)
    while s.contains(".") && s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    if s == "-0" { return "0" }
    return s
}

/// JS `key.replace(/([A-Z])/gu, " $1")` then uppercase first character.
func bsTitleCase(_ key: String) -> String {
    var out = ""
    for ch in key {
        if ch.isUppercase && ch.isASCII { out += " " }
        out.append(ch)
    }
    if let first = out.first {
        out = String(first).uppercased() + String(out.dropFirst())
    }
    return out
}

enum BSOutVal {
    case number(Double)
    case string(String)
    case bool(Bool)
    case array([String])

    var display: String {
        switch self {
        case .number(let v): return bsDisplay(v)
        case .string(let s): return s
        case .bool(let b): return b ? "true" : "false"
        case .array(let items):
            var s = items.prefix(20).joined(separator: ", ")
            if items.count > 20 { s += " … (+\(items.count - 20))" }
            return s
        }
    }
    var metadata: MetadataValue? {
        switch self {
        case .number(let v): return .number(v)
        case .string(let s): return .string(s)
        case .bool(let b): return .bool(b)
        case .array: return nil
        }
    }
}

/// Mirrors web `computed()`: text lines `Title: value`, scalar metadata only.
func bsComputedOutput(_ pairs: [(String, BSOutVal)]) -> ToolOutput {
    let text = pairs.map { "\(bsTitleCase($0.0)): \($0.1.display)" }.joined(separator: "\n")
    var metadata: [String: MetadataValue] = [:]
    for (k, v) in pairs {
        if let m = v.metadata { metadata[k] = m }
    }
    return ToolOutput(text: text, preview: .text(text), metadata: metadata)
}

func bsUTF16Len(_ s: String) -> Int { s.utf16.count }
func bsCodePoints(_ s: String) -> Int { s.unicodeScalars.count }

// MARK: - Caption family (caption-formatter dispatch)

private let bsCharLimits: [(platform: String, limit: Int)] = [
    ("X / Twitter", 280),
    ("Instagram caption", 2200),
    ("Instagram hashtag", 30),
    ("LinkedIn post", 3000),
    ("TikTok caption", 2200),
    ("YouTube title", 100),
    ("YouTube description", 5000),
    ("SEO title", 60),
    ("SEO description", 155),
    ("SMS", 160),
]

func bsHashtags(_ text: String) -> [String] {
    bsUniqueMatches(text, pattern: "#[A-Za-z0-9_]+")
}
func bsMentions(_ text: String) -> [String] {
    bsUniqueMatches(text, pattern: "@[A-Za-z0-9_.]+")
}
private func bsUniqueMatches(_ text: String, pattern: String) -> [String] {
    guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
    let range = NSRange(text.startIndex..., in: text)
    var seen = Set<String>()
    var out: [String] = []
    for m in re.matches(in: text, range: range) {
        guard let r = Range(m.range, in: text) else { continue }
        let s = String(text[r])
        if seen.insert(s).inserted { out.append(s) }
    }
    return out
}

func bsToHashtag(_ value: String) -> String {
    var cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
    while cleaned.hasPrefix("#") { cleaned.removeFirst() }
    var spaced = ""
    var inBad = false
    for ch in cleaned {
        if ch.isASCII && (ch.isLetter || ch.isNumber) {
            spaced.append(ch); inBad = false
        } else if !inBad {
            spaced.append(" "); inBad = true
        }
    }
    let words = spaced.split(separator: " ").map(String.init)
    guard !words.isEmpty else { return "#" }
    let joined = words.enumerated().map { (i, w) -> String in
        i == 0 ? w.lowercased() : String(w.prefix(1)).uppercased() + String(w.dropFirst()).lowercased()
    }.joined()
    return "#" + joined
}

func bsLineBreaks(_ text: String, width: Int) -> String {
    let paragraphs = text.components(separatedBy: "\n").map {
        $0.hasSuffix("\r") ? String($0.dropLast()) : $0
    }
    return paragraphs.map { paragraph -> String in
        let trimmed = paragraph.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var lines: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : "\(current) \(word)"
            if bsUTF16Len(current) + bsUTF16Len(word) + 1 > width && !current.isEmpty {
                lines.append(current); current = word
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.joined(separator: "\n")
    }.joined(separator: "\n\n")
}

func bsSplitThread(_ text: String, limit: Int, numbered: Bool = true) -> [String] {
    let suffix = numbered ? " (n/N)" : ""
    let usable = max(8, limit - bsUTF16Len(suffix) - 2)
    let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    var parts: [String] = []
    var current = ""
    for word in words {
        let candidate = current.isEmpty ? word : "\(current) \(word)"
        if bsUTF16Len(current) + bsUTF16Len(word) + 1 > usable && !current.isEmpty {
            parts.append(current); current = word
        } else {
            current = candidate
        }
    }
    if !current.isEmpty { parts.append(current) }
    if numbered {
        return parts.enumerated().map { "\( $0.element) (\($0.offset + 1)/\(parts.count))" }
    }
    return parts
}

public struct CaptionFormatterEngine: ToolEngine {
    public let slug: String
    public init(slug: String) { self.slug = slug }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try EngineError.cancelled.throwIfCancelledOrNil(slug: input.slug, progress: progress)
        let o = input.options
        let text = input.text ?? ""
        // Alias slugs force their mode (web wrappers); caption-formatter honours `mode`.
        let mode: String
        switch slug {
        case "hashtag-formatter", "line-break-formatter", "thread-splitter": mode = slug
        default:
            let m = bsStr(o, "mode", "caption")
            mode = ["line-break-formatter", "hashtag-formatter", "thread-splitter"].contains(m) ? m : "caption"
        }

        if mode == "line-break-formatter" {
            let formatted = bsLineBreaks(text, width: max(10, Int(bsNum(o, "width", 32))))
            return bsComputedOutput([
                ("mode", .string(mode)),
                ("characters", .number(Double(bsCodePoints(formatted)))),
                ("formatted", .string(formatted)),
            ])
        }
        if mode == "hashtag-formatter" {
            let source = text.isEmpty ? bsStr(o, "words", "") : text
            var seen = Set<String>()
            var tags: [String] = []
            for entry in source.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
                let tag = bsToHashtag(entry)
                if tag.count > 1 && seen.insert(tag).inserted { tags.append(tag) }
            }
            return bsComputedOutput([
                ("mode", .string(mode)),
                ("count", .number(Double(tags.count))),
                ("hashtags", .array(tags)),
                ("formatted", .string(tags.joined(separator: " "))),
            ])
        }
        if mode == "thread-splitter" {
            let parts = bsSplitThread(text, limit: max(20, Int(bsNum(o, "limit", 280))), numbered: bsBool(o, "numbered", true))
            return bsComputedOutput([
                ("mode", .string(mode)),
                ("parts", .number(Double(parts.count))),
                ("posts", .array(parts)),
                ("formatted", .string(parts.joined(separator: "\n\n---\n\n"))),
            ])
        }
        let platform = bsStr(o, "platform", "instagram")
        let limit = bsCharLimits.first(where: {
            $0.platform.lowercased().contains(platform.lowercased())
        })?.limit ?? 2200
        let chars = bsCodePoints(text)
        let formatted = bsLineBreaks(text, width: max(10, Int(bsNum(o, "width", 36))))
        return bsComputedOutput([
            ("mode", .string("caption")),
            ("platform", .string(platform)),
            ("limit", .number(Double(limit))),
            ("characters", .number(Double(chars))),
            ("remaining", .number(Double(limit - chars))),
            ("hashtags", .array(bsHashtags(text))),
            ("mentions", .array(bsMentions(text))),
            ("formatted", .string(formatted)),
        ])
    }
}

// MARK: - Social character counter (text-analyzer focus=social)

public struct SocialCharacterCounterEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        guard let text = input.text else {
            throw EngineError.invalidInput(slug: input.slug, message: "Text input is required.")
        }
        let o = input.options
        let platform = bsStr(o, "platform", "twitter")
        let limits: [String: Int] = ["twitter": 280, "instagram": 2200, "linkedin": 3000, "facebook": 63206, "tiktok": 1500]
        let limit = Int(bsNum(o, "limit", Double(limits[platform] ?? 280)))
        let count = bsUTF16Len(text)
        let remaining = limit - count
        let tail = remaining >= 0 ? "\(remaining) left" : "\(-remaining) over"
        let textOut = "\(count) / \(limit) characters (\(tail))"
        return ToolOutput(
            text: textOut,
            preview: .text(textOut),
            metadata: [
                "characters": .number(Double(count)),
                "limit": .number(Double(limit)),
                "remaining": .number(Double(remaining)),
                "over": .bool(count > limit),
            ]
        )
    }
}

// MARK: - Compound-interest calculators (10 business slugs)

public struct CompoundBusinessEngine: ToolEngine {
    public let slug: String
    public init(slug: String) { self.slug = slug }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        // Registry/caller may route by `mode` (catalog preset) when slug is generic.
        let effective = ["break-even-calculator", "commission-calculator", "conversion-rate", "cpc-calculator",
                         "cpm-calculator", "ctr-calculator", "markup-calculator", "profit-margin",
                         "revenue-calculator", "roas-calculator"].contains(slug) ? slug : bsStr(o, "mode", slug)
        switch effective {
        case "break-even-calculator":
            let fixedCosts = bsNum(o, "fixedCosts", 10000)
            let price = bsNum(o, "price", 50)
            let variableCost = bsNum(o, "variableCost", 30)
            let contribution = price - variableCost
            guard contribution > 0 else {
                throw EngineError.invalidInput(slug: input.slug, message: "Price must exceed variable cost.")
            }
            return bsComputedOutput([
                ("fixedCosts", .number(fixedCosts)),
                ("price", .number(price)),
                ("variableCost", .number(variableCost)),
                ("contribution", .number(bsRound(contribution, 4))),
                ("breakEvenUnits", .number(Double(Int(ceil(fixedCosts / contribution))))),
                ("breakEvenRevenue", .number(bsRound((fixedCosts / contribution) * price, 2))),
            ])
        case "commission-calculator":
            let sales = bsNum(o, "sales", 100000)
            let rate = bsNum(o, "rate", 5)
            let tier = bsNum(o, "tierRate", 0)
            let threshold = bsNum(o, "threshold", 0)
            let base = sales * (rate / 100)
            let bonus = (threshold > 0 && sales > threshold) ? (sales - threshold) * (tier / 100) : 0
            return bsComputedOutput([
                ("sales", .number(sales)),
                ("rate", .number(rate)),
                ("tierRate", .number(tier)),
                ("threshold", .number(threshold)),
                ("baseCommission", .number(bsRound(base, 2))),
                ("bonus", .number(bsRound(bonus, 2))),
                ("totalCommission", .number(bsRound(base + bonus, 2))),
                ("effectiveRate", .number(bsRound(((base + bonus) / max(1e-9, sales)) * 100, 4))),
            ])
        case "conversion-rate":
            let conversions = bsNum(o, "conversions", 50)
            let visitors = bsNum(o, "visitors", 1000)
            return bsComputedOutput([
                ("conversions", .number(conversions)),
                ("visitors", .number(visitors)),
                ("conversionRate", .number(bsRound((conversions / max(1e-9, visitors)) * 100, 4))),
                ("visitorsPerConversion", .number(bsRound(visitors / max(1e-9, conversions), 4))),
            ])
        case "cpc-calculator":
            let cost = bsNum(o, "cost", 500)
            let clicks = bsNum(o, "clicks", 250)
            return bsComputedOutput([
                ("cost", .number(cost)),
                ("clicks", .number(clicks)),
                ("cpc", .number(bsRound(cost / max(1e-9, clicks), 4))),
                ("clicksPerDollar", .number(bsRound(clicks / max(1e-9, cost), 6))),
            ])
        case "cpm-calculator":
            let cost = bsNum(o, "cost", 500)
            let impressions = bsNum(o, "impressions", 100000)
            return bsComputedOutput([
                ("cost", .number(cost)),
                ("impressions", .number(impressions)),
                ("cpm", .number(bsRound((cost / max(1e-9, impressions)) * 1000, 4))),
                ("costPerImpression", .number(bsRound(cost / max(1e-9, impressions), 6))),
            ])
        case "ctr-calculator":
            let clicks = bsNum(o, "clicks", 250)
            let impressions = bsNum(o, "impressions", 10000)
            return bsComputedOutput([
                ("clicks", .number(clicks)),
                ("impressions", .number(impressions)),
                ("ctr", .number(bsRound((clicks / max(1e-9, impressions)) * 100, 4))),
                ("impressionsPerClick", .number(bsRound(impressions / max(1e-9, clicks), 4))),
            ])
        case "markup-calculator":
            let cost = bsNum(o, "cost", 100)
            let markup = bsNum(o, "markup", 25)
            let price = cost * (1 + markup / 100)
            return bsComputedOutput([
                ("cost", .number(cost)),
                ("markupPercent", .number(markup)),
                ("sellingPrice", .number(bsRound(price, 4))),
                ("grossProfit", .number(bsRound(price - cost, 4))),
                ("marginPercent", .number(bsRound(((price - cost) / max(1e-9, price)) * 100, 4))),
            ])
        case "profit-margin":
            let cost = bsNum(o, "cost", 60)
            let price = bsNum(o, "price", 100)
            let profit = price - cost
            return bsComputedOutput([
                ("cost", .number(cost)),
                ("price", .number(price)),
                ("profit", .number(bsRound(profit, 4))),
                ("marginPercent", .number(bsRound((profit / max(1e-9, price)) * 100, 4))),
                ("markupPercent", .number(bsRound((profit / max(1e-9, cost)) * 100, 4))),
                ("breakEvenPrice", .number(bsRound(cost, 4))),
            ])
        case "revenue-calculator":
            let customers = bsNum(o, "customers", 1000)
            let arpu = bsNum(o, "arpu", 25)
            let growth = bsNum(o, "growth", 5)
            let monthsRaw = bsNum(o, "months", 12)
            let months = Int(min(max(monthsRaw, 0), 1200))
            let now = customers * arpu
            let projected: [Double] = (0..<months).map { i in
                bsRound(now * pow(1 + growth / 100, Double(i + 1)), 2)
            }
            return bsComputedOutput([
                ("customers", .number(customers)),
                ("arpu", .number(arpu)),
                ("growthPercent", .number(growth)),
                ("months", .number(monthsRaw)),
                ("revenueNow", .number(bsRound(now, 2))),
                ("projectedRevenue", .number(projected.last ?? bsRound(now, 2))),
                ("monthly", .array(projected.map(bsDisplay))),
            ])
        case "roas-calculator":
            let revenue = bsNum(o, "revenue", 5000)
            let spend = bsNum(o, "spend", 1000)
            let roas = revenue / max(1e-9, spend)
            return bsComputedOutput([
                ("revenue", .number(revenue)),
                ("spend", .number(spend)),
                ("roas", .number(bsRound(roas, 4))),
                ("roasPercent", .number(bsRound(roas * 100, 2))),
                ("profit", .number(bsRound(revenue - spend, 2))),
                ("breakEvenRoas", .number(1)),
            ])
        default:
            throw EngineError.unsupported(slug: input.slug, reason: "This calculator is not available in the native app yet.")
        }
    }
}

extension EngineError {
    /// Throws `cancelled` when the progress sink reports cancellation.
    func throwIfCancelledOrNil(slug: String, progress: ProgressSink) throws {
        if progress.isCancelled { throw self }
    }
}

// MARK: - Factory

public enum BusinessSocialPackage {
    public static func engines() -> [String: any ToolEngine] {
        var out: [String: any ToolEngine] = [:]
        for slug in ["caption-formatter", "hashtag-formatter", "line-break-formatter", "thread-splitter"] {
            out[slug] = CaptionFormatterEngine(slug: slug)
        }
        for slug in ["break-even-calculator", "commission-calculator", "conversion-rate", "cpc-calculator",
                     "cpm-calculator", "ctr-calculator", "markup-calculator", "profit-margin",
                     "revenue-calculator", "roas-calculator"] {
            out[slug] = CompoundBusinessEngine(slug: slug)
        }
        for slug in ["bill-generator", "credit-note", "expense-report", "invoice-generator", "invoice-hours",
                     "packing-slip", "proforma-invoice", "purchase-order", "quote-generator", "receipt-generator"] {
            out[slug] = InvoicePDFEngine(slug: slug)
        }
        out["social-character-counter"] = SocialCharacterCounterEngine()
        return out
    }
}
