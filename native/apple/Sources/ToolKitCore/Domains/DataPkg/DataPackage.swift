import Foundation

public enum DataPackage {
    public static func engines() -> [String: any ToolEngine] {
        var out: [String: any ToolEngine] = [:]
        for slug in dpDataSlugs {
            out[slug] = DataSlugEngine(slug: slug)
        }
        return out
    }
}

let dpDataSlugs: [String] = [
    "csv-analyzer", "csv-chart", "csv-cleaner", "csv-delimiter-converter",
    "csv-duplicates", "csv-formatter", "csv-merge-columns", "csv-missing",
    "csv-sort-filter", "csv-split-column", "csv-studio", "csv-to-json",
    "csv-to-sql", "csv-to-tsv", "csv-validator", "json-diff", "json-escape",
    "json-flatten", "json-formatter", "json-minifier", "json-path",
    "json-schema", "json-sort-keys", "json-studio", "json-to-csv",
    "json-to-sql", "json-to-typescript", "json-unescape", "json-unflatten",
    "json-validator", "json-viewer", "mock-csv", "mock-data-generator",
    "percentile-calculator", "standard-deviation", "statistics-calculator",
    "tsv-to-csv", "yaml-json",
]

// MARK: - Option helpers (web sopt/bopt/nopt semantics)

func dpSopt(_ input: ToolInput, _ key: String, _ fallback: String) -> String {
    if case .string(let s) = input.options.values[key] { return s }
    return fallback
}

func dpBopt(_ input: ToolInput, _ key: String, _ fallback: Bool) -> Bool {
    guard let v = input.options.values[key] else { return fallback }
    switch v {
    case .bool(let b): return b
    case .string(let s): return s == "true" || s == "1" || s == "yes"
    default: return fallback
    }
}

func dpNopt(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard let v = input.options.values[key] else { return fallback }
    let n: Double?
    switch v {
    case .number(let d): n = d
    case .string(let s): n = Double(s)
    default: n = nil
    }
    if let n, n.isFinite { return n }
    return fallback
}

func dpHasOpt(_ input: ToolInput, _ key: String) -> Bool {
    input.options.values[key] != nil
}

func dpCheckSize(_ text: String, slug: String) throws {
    if text.utf8.count > 10 * 1024 * 1024 {
        throw EngineError.tooLarge(slug: slug, message: "Input exceeds the 10 MiB limit.")
    }
}

func dpRequiredText(_ input: ToolInput, slug: String) throws -> String {
    if let t = input.text {
        try dpCheckSize(t, slug: slug)
        return t
    }
    if let f = input.files.first, let s = String(data: f.data, encoding: .utf8) {
        try dpCheckSize(s, slug: slug)
        return s
    }
    throw EngineError.invalidInput(slug: slug, message: "Text input is required.")
}

func dpSecondText(_ input: ToolInput, slug: String) throws -> String {
    for key in ["second", "compare", "right"] {
        if case .string(let s) = input.options.values[key] {
            try dpCheckSize(s, slug: slug)
            return s
        }
    }
    if input.files.count >= 2, let s = String(data: input.files[1].data, encoding: .utf8) {
        try dpCheckSize(s, slug: slug)
        return s
    }
    throw EngineError.invalidInput(slug: slug, message: "A second text is required. Supply it as the 'second' option or a handoff.")
}

func dpIndentOption(_ input: ToolInput, fallback: Int = 2) -> DPIndent {
    if case .string(let s) = input.options.values["indent"], s == "tab" {
        return .tab
    }
    let n = dpNopt(input, "indent", Double(fallback))
    let clamped = min(10, max(0, Int(n)))
    return clamped == 0 ? .compact : .spaces(clamped)
}

func dpMaybeSorted(_ v: DPValue, _ input: ToolInput) -> DPValue {
    dpBopt(input, "sortKeys", false) ? dpSortKeys(v) : v
}

func dpOut(_ text: String, kind: PreviewKind = .text, metadata: [String: MetadataValue] = [:], caption: String? = nil) -> ToolOutput {
    ToolOutput(text: text, preview: PreviewPayload(kind: kind, text: text, caption: caption), metadata: metadata)
}

func dpMeta(_ pairs: [(String, Double)]) -> [String: MetadataValue] {
    var m: [String: MetadataValue] = [:]
    for (k, v) in pairs { m[k] = .number(v) }
    return m
}

func dpRound4(_ v: Double) -> Double { floor(v * 10000 + 0.5) / 10000 }
func dpRound3(_ v: Double) -> Double { floor(v * 1000 + 0.5) / 1000 }

// MARK: - Alias resolution (web runDataAlias)

let dpViewAlias: [String: String] = [
    "columns": "csv-analyzer", "clean": "csv-cleaner", "chart": "csv-chart",
    "duplicates": "csv-duplicates", "missing": "csv-missing", "split": "csv-split-column",
    "merge": "csv-merge-columns", "sort": "csv-sort-filter", "json": "csv-to-json",
    "from-json": "json-to-csv", "from-tsv": "tsv-to-csv", "tsv": "csv-to-tsv",
    "delimiter": "csv-delimiter-converter", "validate": "csv-validator",
    "format": "csv-formatter", "sql": "csv-to-sql", "raw": "json-formatter",
    "tree": "json-viewer", "schema": "json-schema", "diff": "json-diff",
    "yaml": "yaml-json", "minify": "json-minifier", "flatten": "json-flatten",
    "unflatten": "json-unflatten", "escape": "json-escape", "unescape": "json-unescape",
    "path": "json-path", "typescript": "json-to-typescript",
]

func dpResolveSlug(_ slug: String, _ input: ToolInput) -> String {
    let valid = Set(dpDataSlugs)
    let view = dpSopt(input, "view", "")
    if !view.isEmpty, var target = dpViewAlias[view] {
        let head = (input.text ?? "").drop(while: { $0.isWhitespace })
        let looksJson = head.first == "{" || head.first == "["
        if view == "sql" && looksJson { target = "json-to-sql" }
        if view == "sort" && looksJson { target = "json-sort-keys" }
        if view == "validate" && looksJson { target = "json-validator" }
        if target != slug && valid.contains(target) { return target }
    }
    let mode = dpSopt(input, "mode", "")
    if !mode.isEmpty && mode != slug && valid.contains(mode) { return mode }
    if slug == "mock-data-generator" && dpSopt(input, "format", "json") == "csv" {
        return "mock-csv"
    }
    return slug
}

struct DataSlugEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        let effective = dpResolveSlug(slug, input)
        return try await dpRunData(slug: effective, errorSlug: slug, input: input, progress: progress)
    }
}

// MARK: - CSV helpers

func dpParseCSVFor(_ input: ToolInput, slug: String, delimiterKey: String = "delimiter", fallback: String = ",") throws -> DPCsvData {
    let text = try dpRequiredText(input, slug: slug)
    let delim = dpInputDelimiter(input, key: delimiterKey, fallback: fallback, text: text)
    return try dpParseCSV(text, slug: slug, delimiter: delim, hasHeader: !dpHasHeaderFalse(input))
}

func dpTableOut(_ headers: [String], _ rows: [[String]], text: String, metadata: [String: MetadataValue] = [:]) -> ToolOutput {
    dpOut(text, kind: .table, metadata: metadata)
}

func dpRowsAsObjects(_ data: DPCsvData) -> [DPValue] {
    data.rows.map { row in
        .object(zip(data.headers, row).map { ($0.0, .string($0.1)) })
    }
}

// MARK: - SQL helpers (web port)

func dpSQLIdentifier(_ name: String, _ dialect: String) -> String {
    let clean = name.map { $0.isLetter || $0.isNumber ? $0 : "_" }
    let c = String(clean)
    if dialect == "mysql" { return "`\(c)`" }
    if dialect == "mssql" { return "[\(c)]" }
    return "\"\(c)\""
}

func dpSQLLiteral(_ value: DPValue) -> String {
    switch value {
    case .null: return "NULL"
    case .string(let s):
        if s.isEmpty { return "NULL" }
        return "'" + s.replacingOccurrences(of: "'", with: "''") + "'"
    case .number(let d): return dpJSNumberString(d)
    case .bool(let b): return b ? "TRUE" : "FALSE"
    default: return "'" + dpJSString(value).replacingOccurrences(of: "'", with: "''") + "'"
    }
}

func dpSQLLiteralString(_ s: String?) -> String {
    guard let s, !s.isEmpty else { return "NULL" }
    return "'" + s.replacingOccurrences(of: "'", with: "''") + "'"
}

func dpInserts(headers: [String], rows: [[String]], table: String = "data", dialect: String = "postgres", slug: String) throws -> String {
    if headers.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "At least one column is required for SQL output.")
    }
    let t = dpSQLIdentifier(table, dialect)
    let cols = headers.map { dpSQLIdentifier($0, dialect) }.joined(separator: ", ")
    return rows.map { row in
        let vals = headers.indices.map { i -> String in
            i < row.count ? dpSQLLiteralString(row[i]) : "NULL"
        }.joined(separator: ", ")
        return "INSERT INTO \(t) (\(cols)) VALUES (\(vals));"
    }.joined(separator: "\n")
}

func dpCreateTable(headers: [String], table: String = "data", dialect: String = "postgres") -> String {
    let t = dpSQLIdentifier(table, dialect)
    let defs = headers.map { "  \(dpSQLIdentifier($0, dialect)) TEXT" }.joined(separator: ",\n")
    return "CREATE TABLE \(t) (\n\(defs)\n);"
}

// MARK: - Statistics

func dpNumbersFrom(_ input: ToolInput, slug: String) throws -> [Double] {
    var raw: String? = nil
    if let v = input.options.values["values"] {
        switch v {
        case .list(let list): raw = list.joined(separator: ",")
        case .string(let s) where !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty: raw = s
        default: break
        }
    }
    if raw == nil {
        raw = try dpRequiredText(input, slug: slug)
    }
    let text = raw!
    try dpCheckSize(text, slug: slug)
    let tokens = text.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" }).map(String.init)
    let values = tokens.compactMap { dpJSNumber($0) }.filter { $0.isFinite }
    if values.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "No numeric values found. Supply numbers as text or in the 'values' option.")
    }
    return values
}

func dpQuantile(_ sorted: [Double], _ q: Double) -> Double {
    if sorted.isEmpty { return 0 }
    let pos = Double(sorted.count - 1) * q
    let low = Int(floor(pos))
    let high = Int(ceil(pos))
    return sorted[low] + (sorted[high] - sorted[low]) * (pos - Double(low))
}

struct DPStats {
    var count: Int
    var mean: Double
    var median: Double
    var mode: [Double]
    var min: Double
    var max: Double
    var range: Double
    var variancePopulation: Double
    var varianceSample: Double
    var stdDevPopulation: Double
    var stdDevSample: Double
    var q1: Double
    var q2: Double
    var q3: Double
    var iqr: Double
    var outliers: [Double]
    var sorted: [Double]
}

func dpStats(_ values: [Double]) -> DPStats {
    let sorted = values.sorted()
    let n = values.count
    let mean = values.reduce(0, +) / Double(n)
    let variance = values.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n)
    var counts: [Double: Int] = [:]
    var order: [Double] = []
    for v in values {
        if counts[v] == nil { order.append(v) }
        counts[v, default: 0] += 1
    }
    let maxCount = order.map { counts[$0]! }.max() ?? 0
    let mode = order.filter { counts[$0]! == maxCount }
    let q1 = dpQuantile(sorted, 0.25)
    let q3 = dpQuantile(sorted, 0.75)
    let iqr = q3 - q1
    return DPStats(
        count: n, mean: mean, median: dpQuantile(sorted, 0.5), mode: mode,
        min: sorted[0], max: sorted[n - 1], range: sorted[n - 1] - sorted[0],
        variancePopulation: variance,
        varianceSample: n > 1 ? variance * Double(n) / Double(n - 1) : 0,
        stdDevPopulation: variance.squareRoot(),
        stdDevSample: n > 1 ? (variance * Double(n) / Double(n - 1)).squareRoot() : 0,
        q1: q1, q2: dpQuantile(sorted, 0.5), q3: q3, iqr: iqr,
        outliers: sorted.filter { $0 < q1 - 1.5 * iqr || $0 > q3 + 1.5 * iqr },
        sorted: sorted)
}

// MARK: - Mock data

func dpSeededRand(seed: Int) -> () -> Double {
    var state = UInt32(bitPattern: Int32(truncatingIfNeeded: seed)) // seed >>> 0 via bit pattern for in-range seeds
    // Recompute as UInt32 from the double seed value to match JS >>> semantics.
    state = UInt32(truncatingIfNeeded: seed)
    return {
        state = state &* 1664525 &+ 1013904223
        return Double(state) / 4294967296.0
    }
}

let dpUserFields = ["id", "name", "email", "age", "city", "active"]
let dpOrderFields = ["id", "userId", "total", "status", "created"]

func dpMockValue(field: String, i: Int, rand: () -> Double) -> DPValue {
    let f = field.lowercased()
    if f.hasSuffix("id") { return .number(Double(i + 1)) }
    if f.contains("name") {
        let names = ["Avery", "Blair", "Casey", "Devon", "Elliot", "Finley"]
        return .string(names[Int(floor(rand() * 6))])
    }
    if f.contains("email") { return .string("user\(i + 1)@example.com") }
    if f.contains("age") { return .number(Double(18 + Int(floor(rand() * 60)))) }
    if f.contains("price") || f.contains("amount") || f.contains("total") {
        return .number(floor(rand() * 100000 + 0.5) / 100)
    }
    if f.contains("date") || f.contains("created") || f.contains("updated") {
        let days = Int(floor(rand() * 700))
        var comps = DateComponents()
        comps.year = 2024; comps.month = 1; comps.day = 1
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = cal.date(from: comps)!
        let date = cal.date(byAdding: .day, value: days, to: base)!
        let y = cal.component(.year, from: date)
        let m = cal.component(.month, from: date)
        let d = cal.component(.day, from: date)
        return .string(String(format: "%04d-%02d-%02d", y, m, d))
    }
    if f.contains("active") || f.contains("enabled") || f.contains("paid") {
        return .bool(rand() > 0.5)
    }
    if f.contains("city") {
        let cities = ["London", "Paris", "Tokyo", "Delhi", "Toronto"]
        return .string(cities[Int(floor(rand() * 5))])
    }
    if f.contains("status") {
        let sts = ["pending", "active", "shipped", "cancelled"]
        return .string(sts[Int(floor(rand() * 4))])
    }
    return .string("value-\(i + 1)")
}

func dpMockRecords(_ input: ToolInput, defaultFields: [String]) -> [DPValue] {
    let countD = dpNopt(input, "count", 10)
    let count = min(1000.0, max(1.0, countD))
    let kind = dpSopt(input, "kind", "users")
    let fields = kind == "orders" ? dpOrderFields : defaultFields
    let seed = dpNopt(input, "seed", 42)
    let rand = dpSeededRand(seed: Int(seed))
    var records: [DPValue] = []
    var i = 0
    while Double(i) < count {
        records.append(.object(fields.map { ($0, dpMockValue(field: $0, i: i, rand: rand)) }))
        i += 1
    }
    return records
}

// MARK: - Chart SVG (web renderSvgChart port)

func dpToFixed2(_ v: Double) -> String {
    String(format: "%.2f", v)
}

func dpRenderChart(type: String, points: [(label: String, value: Double)], title: String) -> String {
    func numFmt(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 && abs(v) < 9.0e15 ? String(Int(v)) : String(v)
    }
    let width = 720.0, height = 420.0, pad = 48.0
    let maxV = max(1.0, points.map { abs($0.value) }.max() ?? 1)
    let minV = min(0.0, points.map { $0.value }.min() ?? 0)
    func scale(_ v: Double) -> Double {
        pad + (height - pad * 2) * (1 - (v - minV) / ((maxV - minV) == 0 ? 1 : (maxV - minV)))
    }
    let colors = ["#3b82f6", "#10b981", "#f59e0b", "#ef4444", "#8b5cf6"]
    var body = ""
    if type == "pie" {
        let totalRaw = points.reduce(0.0) { $0 + max(0, $1.value) }
        let total = totalRaw == 0 ? 1.0 : totalRaw
        var angle = -Double.pi / 2
        let cx = width / 2, cy = height / 2 + 10
        let r = min(width, height) / 2 - pad
        for (idx, p) in points.enumerated() {
            let a = (max(0, p.value) / total) * Double.pi * 2
            let x1 = cx + r * cos(angle), y1 = cy + r * sin(angle)
            angle += a
            let x2 = cx + r * cos(angle), y2 = cy + r * sin(angle)
            body += "<path d=\"M \(numFmt(cx)) \(numFmt(cy)) L \(dpToFixed2(x1)) \(dpToFixed2(y1)) A \(numFmt(r)) \(numFmt(r)) 0 \(a > Double.pi ? 1 : 0) 1 \(dpToFixed2(x2)) \(dpToFixed2(y2)) Z\" fill=\"\(colors[idx % colors.count])\" stroke=\"#fff\"/>"
        }
    } else if type == "scatter" {
        body = points.enumerated().map { (idx, p) in
            let cx = pad + (Double(idx) + 0.5) * ((width - pad * 2) / Double(max(points.count, 1)))
            return "<circle cx=\"\(dpToFixed2(cx))\" cy=\"\(dpToFixed2(scale(p.value)))\" r=\"6\" fill=\"\(colors[idx % colors.count])\"/>"
        }.joined()
    } else if type == "line" {
        let coords = points.enumerated().map { (idx, p) in
            "\(dpToFixed2(pad + Double(idx) * ((width - pad * 2) / Double(max(points.count - 1, 1))))),\(dpToFixed2(scale(p.value)))"
        }.joined(separator: " ")
        body = "<polyline points=\"\(coords)\" fill=\"none\" stroke=\"#3b82f6\" stroke-width=\"3\"/>" +
            points.enumerated().map { (idx, p) in
                "<circle cx=\"\(dpToFixed2(pad + Double(idx) * ((width - pad * 2) / Double(max(points.count - 1, 1)))) )\" cy=\"\(dpToFixed2(scale(p.value)))\" r=\"3\" fill=\"#3b82f6\"/>"
            }.joined()
    } else if type == "histogram" {
        let bins = 12
        var counts = [Int](repeating: 0, count: bins)
        for p in points {
            let idx = min(bins - 1, Int(floor(((p.value - minV) / ((maxV - minV) == 0 ? 1 : (maxV - minV))) * Double(bins))))
            counts[max(0, idx)] += 1
        }
        let bw = (width - pad * 2) / Double(bins)
        let maxC = Double(max(counts.max() ?? 1, 1))
        body = counts.enumerated().map { (idx, c) in
            let h = Double(c) / maxC * (height - pad * 2)
            return "<rect x=\"\(dpToFixed2(pad + Double(idx) * bw))\" y=\"\(dpToFixed2(height - pad - h))\" width=\"\(dpToFixed2(bw - 2))\" height=\"\(dpToFixed2(h))\" fill=\"#3b82f6\"/>"
        }.joined()
    } else {
        let bw = (width - pad * 2) / Double(max(points.count, 1))
        body = points.enumerated().map { (idx, p) in
            let h = height - pad - scale(p.value)
            return "<rect x=\"\(dpToFixed2(pad + Double(idx) * bw))\" y=\"\(dpToFixed2(scale(p.value)))\" width=\"\(dpToFixed2(bw - 4))\" height=\"\(dpToFixed2(h))\" fill=\"\(colors[idx % colors.count])\"/>"
        }.joined()
    }
    let axis = "<line x1=\"\(numFmt(pad))\" y1=\"\(numFmt(height - pad))\" x2=\"\(numFmt(width - pad))\" y2=\"\(numFmt(height - pad))\" stroke=\"#94a3b8\"/><line x1=\"\(numFmt(pad))\" y1=\"\(numFmt(pad))\" x2=\"\(numFmt(pad))\" y2=\"\(numFmt(height - pad))\" stroke=\"#94a3b8\"/>"
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(numFmt(width)) \(numFmt(height))\" role=\"img\"><title>\(dpEscapeHTML(title))</title>\(axis)\(body)</svg>"
}
