import Foundation

struct DPCsvData {
    var headers: [String]
    var rows: [[String]] // aligned to headers
    var errors: [String] // "Row n: message"
    var firstErrorMessage: String?
    var delimiter: Character
}

struct DPRawCSV {
    var rows: [[String]]
    var unterminatedRow: Int? // data-row index (0-based, header is -1 handled by caller offset)
    var unterminatedLine: Int?
}

// Papaparse-like parser: quoted fields, "" escapes, embedded newlines,
// CRLF/CR/LF endings. Greedy empty-line skipping happens in the caller.
func dpParseCSVRaw(_ text: String, delimiter: Character) -> DPRawCSV {
    var src = text
    if src.hasPrefix("\u{FEFF}") { src = String(src.unicodeScalars.dropFirst()) }
    // Scalars, not Characters: Swift clusters CRLF into one Character,
    // which would hide line endings from the tokenizer.
    let scalars = Array(src.unicodeScalars)
    let delim = delimiter.unicodeScalars.first ?? ","
    let quote: UnicodeScalar = "\""
    var rows: [[String]] = []
    var row: [String] = []
    var field = ""
    var inQuotes = false
    var atFieldStart = true
    var quotedField = false
    var dirty = false
    var unterminated = false
    var i = 0
    func newlineLen(at idx: Int) -> Int {
        if scalars[idx].value == 13 && idx + 1 < scalars.count && scalars[idx + 1].value == 10 { return 2 }
        return 1
    }
    while i < scalars.count {
        let c = scalars[i]
        if inQuotes {
            if c == quote {
                if i + 1 < scalars.count && scalars[i + 1] == quote {
                    field.unicodeScalars.append(quote); i += 2
                } else {
                    inQuotes = false; i += 1
                }
            } else {
                field.unicodeScalars.append(c); i += 1
            }
            dirty = true
        } else if c == quote && atFieldStart && !quotedField {
            inQuotes = true
            quotedField = true
            dirty = true
            i += 1
        } else if c == delim {
            row.append(field); field = ""
            atFieldStart = true; quotedField = false
            dirty = true
            i += 1
        } else if c.value == 13 || c.value == 10 {
            row.append(field); field = ""
            rows.append(row); row = []
            atFieldStart = true; quotedField = false
            dirty = false
            i += newlineLen(at: i)
        } else {
            field.unicodeScalars.append(c)
            atFieldStart = false
            dirty = true
            i += 1
        }
    }
    if inQuotes { unterminated = true }
    if dirty || !row.isEmpty || quotedField {
        row.append(field)
        rows.append(row)
    }
    return DPRawCSV(rows: rows, unterminatedRow: unterminated ? rows.count - 1 : nil, unterminatedLine: unterminated ? rows.count : nil)
}

func dpIsBlankRow(_ row: [String]) -> Bool {
    row.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

func dpDetectDelimiter(_ text: String) -> Character {
    let candidates: [Character] = [",", ";", "\t", "|"]
    var best: Character = ","
    var bestScore = 0
    for cand in candidates {
        let raw = dpParseCSVRaw(text, delimiter: cand)
        let rows = raw.rows.filter { !dpIsBlankRow($0) }.prefix(5)
        var counts: [Int: Int] = [:]
        for r in rows where r.count > 1 { counts[r.count, default: 0] += 1 }
        guard let (modeCount, freq) = counts.max(by: { a, b in
            a.value != b.value ? a.value < b.value : a.key < b.key
        }) else { continue }
        let score = freq * 100 + modeCount
        if score > bestScore {
            bestScore = score
            best = cand
        }
    }
    return best
}

func dpInputDelimiter(_ input: ToolInput, key: String, fallback: String, text: String) -> Character {
    let raw = dpSopt(input, key, fallback)
    switch raw {
    case "comma", "csv": return ","
    case "tab", "tsv": return "\t"
    case "semicolon": return ";"
    case "pipe": return "|"
    case "auto", "detect", "": return dpDetectDelimiter(text)
    default: return raw.first ?? ","
    }
}

func dpOutputDelimiter(_ input: ToolInput, key: String, fallback: String) -> Character {
    let raw = dpSopt(input, key, fallback)
    switch raw {
    case "comma", "csv", "auto", "detect", "": return ","
    case "tab", "tsv": return "\t"
    case "semicolon": return ";"
    case "pipe": return "|"
    default: return raw.first ?? ","
    }
}

func dpHasHeaderFalse(_ input: ToolInput) -> Bool {
    guard let v = input.options.values["hasHeader"] else { return false }
    return v.boolValue == false
}

// Parse CSV text into header-aligned rows, porting web parseCsv:
// header trim, empty headers filtered, greedy skipping, ragged errors.
func dpParseCSV(_ text: String, slug: String, delimiter: Character, hasHeader: Bool = true) throws -> DPCsvData {
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "CSV input is empty.")
    }
    let raw = dpParseCSVRaw(text, delimiter: delimiter)
    let lines = raw.rows.filter { !dpIsBlankRow($0) }
    guard !lines.isEmpty else {
        throw EngineError.invalidInput(slug: slug, message: "CSV input is empty.")
    }
    var errors: [String] = []
    var firstMessage: String? = nil
    if raw.unterminatedRow != nil {
        // Papa reports the quote error against its internal row counter
        // (header counts as row 0 for quoted errors in the probe output).
        let msg = "Quoted field unterminated"
        errors.append("Row \(max(raw.unterminatedLine ?? 1, 1)): \(msg)")
        firstMessage = msg
    }
    if !hasHeader {
        let cols = lines.map { $0.count }.max() ?? 0
        let headers = (0..<cols).map { "Column \($0 + 1)" }
        let rows = lines.map { r in (0..<cols).map { $0 < r.count ? r[$0] : "" } }
        return DPCsvData(headers: headers, rows: rows, errors: errors, firstErrorMessage: firstMessage, delimiter: delimiter)
    }
    let rawHeader = lines[0]
    // kept columns: non-empty trimmed header names, with their source indexes
    var keptIdx: [Int] = []
    var headers: [String] = []
    for (idx, h) in rawHeader.enumerated() {
        let t = h.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
            keptIdx.append(idx)
            headers.append(t)
        }
    }
    var rows: [[String]] = []
    for r in lines.dropFirst() {
        let dataIdx = rows.count
        if r.count != rawHeader.count {
            let kind = r.count < rawHeader.count ? "Too few fields" : "Too many fields"
            let msg = "\(kind): expected \(rawHeader.count) fields but parsed \(r.count)"
            errors.append("Row \(dataIdx): \(msg)")
            if firstMessage == nil { firstMessage = msg }
        }
        rows.append(keptIdx.map { $0 < r.count ? r[$0] : "" })
    }
    if errors.count > 0 && rows.isEmpty, let f = firstMessage {
        throw EngineError.invalidInput(slug: slug, message: "CSV parse error: \(f)")
    }
    return DPCsvData(headers: headers, rows: rows, errors: errors, firstErrorMessage: firstMessage, delimiter: delimiter)
}

func dpCSVQuote(_ field: String, delimiter: Character, force: Bool = false) -> String {
    if force || field.contains(delimiter) || field.contains("\"") || field.contains("\n") || field.contains("\r") {
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    return field
}

func dpCSVText(headers: [String], rows: [[String]], delimiter: Character = ",", quoteAll: Bool = false) -> String {
    var lines: [String] = []
    lines.append(headers.map { dpCSVQuote($0, delimiter: delimiter, force: quoteAll) }.joined(separator: String(delimiter)))
    for r in rows {
        lines.append(r.map { dpCSVQuote($0, delimiter: delimiter, force: quoteAll) }.joined(separator: String(delimiter)))
    }
    return lines.joined(separator: "\n")
}

func dpCSVText(_ data: DPCsvData, delimiter: Character = ",") -> String {
    dpCSVText(headers: data.headers, rows: data.rows, delimiter: delimiter)
}
