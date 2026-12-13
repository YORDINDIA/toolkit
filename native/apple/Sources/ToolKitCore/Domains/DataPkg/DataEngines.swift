import Foundation

func dpRunData(slug: String, errorSlug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let slugErr = errorSlug
    func inv(_ message: String) -> EngineError { .invalidInput(slug: slugErr, message: message) }

    switch slug {
    // MARK: CSV studio family
    case "csv-studio":
        let data = try dpParseCSVFor(input, slug: slugErr)
        let text = dpCSVText(data, delimiter: data.delimiter)
        return dpOut(text, kind: .table,
                     metadata: dpMeta([("rows", Double(data.rows.count)), ("columns", Double(data.headers.count))]),
                     caption: "\(data.rows.count) rows, \(data.headers.count) columns")

    case "csv-analyzer":
        let data = try dpParseCSVFor(input, slug: slugErr)
        var lines: [String] = []
        for header in data.headers {
            let hi = data.headers.firstIndex(of: header)!
            let values = data.rows.map { $0[hi] }
            let nonempty = values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let numeric = nonempty.compactMap { dpJSNumber($0) }.filter { $0.isFinite }
            let kind: String
            if numeric.count == nonempty.count && !nonempty.isEmpty {
                kind = "number"
            } else if nonempty.allSatisfy({ dpRegexMatch($0, #"^\d{4}-\d{2}-\d{2}"#) }) {
                kind = "date"
            } else if nonempty.allSatisfy({ $0.contains("@") }) {
                kind = "email"
            } else if nonempty.allSatisfy({ dpRegexMatch($0, #"^https?://"#) }) {
                kind = "url"
            } else if nonempty.allSatisfy({ dpRegexMatch($0, #"(?i)^(true|false|yes|no|0|1)$"#) }) {
                kind = "boolean"
            } else {
                kind = "string"
            }
            let distinct = Set(nonempty).count
            lines.append("\(header): \(kind), missing \(values.count - nonempty.count), distinct \(distinct)")
        }
        let text = lines.joined(separator: "\n")
        return dpOut(text, kind: .table, metadata: dpMeta([("columns", Double(data.headers.count)), ("rows", Double(data.rows.count))]))

    case "csv-cleaner":
        var data = try dpParseCSVFor(input, slug: slugErr)
        if dpBopt(input, "trim", true) {
            data.rows = data.rows.map { $0.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        }
        if dpBopt(input, "removeEmptyRows", true) {
            data.rows = data.rows.filter { row in row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        }
        if dpBopt(input, "dedupe", true) {
            var seen = Set<String>()
            data.rows = data.rows.filter { row in
                let key = row.joined(separator: "\u{0}")
                if seen.contains(key) { return false }
                seen.insert(key); return true
            }
        }
        let drop = dpSopt(input, "dropColumns", "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !drop.isEmpty {
            let keep = data.headers.indices.filter { !drop.contains(data.headers[$0]) }
            data.headers = keep.map { data.headers[$0] }
            data.rows = data.rows.map { row in keep.map { idx in idx < row.count ? row[idx] : "" } }
        }
        if case .string(let renameRaw) = input.options.values["rename"], renameRaw.hasPrefix("{") {
            if case .success(let renameVal) = dpParseJSON(renameRaw), case .object(let pairs) = renameVal {
                let map = Dictionary(uniqueKeysWithValues: pairs.map { ($0.0, dpJSString($0.1)) })
                data.headers = data.headers.map { map[$0] ?? $0 }
            }
        }
        let text = dpCSVText(data) // web csv-cleaner always comma
        return dpOut(text, kind: .table, metadata: dpMeta([("rows", Double(data.rows.count))]))

    case "csv-chart":
        return try dpRunCSVChart(input, slug: slugErr)

    case "csv-duplicates":
        let data = try dpParseCSVFor(input, slug: slugErr)
        var groups: [(String, [Int])] = []
        var indexByKey: [String: Int] = [:]
        for (i, row) in data.rows.enumerated() {
            let key = row.joined(separator: "\u{0}")
            if let gi = indexByKey[key] {
                groups[gi].1.append(i)
            } else {
                indexByKey[key] = groups.count
                groups.append((key, [i]))
            }
        }
        let dup = groups.filter { $0.1.count > 1 }
        let remove = dpBopt(input, "remove", false)
        let kept: [[String]]
        if remove {
            kept = data.rows.enumerated().compactMap { (i, row) in
                let key = row.joined(separator: "\u{0}")
                return groups[indexByKey[key]!].1.first == i ? row : nil
            }
        } else { kept = data.rows }
        let text: String
        if remove {
            text = dpCSVText(headers: data.headers, rows: kept)
        } else {
            text = dup.map { "Rows \($0.1.map { String($0 + 1) }.joined(separator: ", ")): \($0.0.split(separator: "\u{0}", omittingEmptySubsequences: false).joined(separator: " | "))" }.joined(separator: "\n")
            if dup.isEmpty {
                return dpOut("No duplicate rows.", metadata: dpMeta([("duplicateGroups", 0), ("removed", 0)]))
            }
        }
        return dpOut(text, metadata: dpMeta([("duplicateGroups", Double(dup.count)), ("removed", Double(data.rows.count - kept.count))]))

    case "csv-missing":
        let data = try dpParseCSVFor(input, slug: slugErr)
        let lines = data.headers.indices.map { hi -> String in
            let missing = data.rows.filter { $0[hi].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
            let percent = floor(Double(missing) / Double(max(data.rows.count, 1)) * 1000 + 0.5) / 10
            return "\(data.headers[hi]): \(missing) missing (\(dpJSNumberString(percent))%)"
        }
        return dpOut(lines.joined(separator: "\n"), kind: .table, metadata: dpMeta([("columns", Double(data.headers.count))]))

    case "csv-split-column":
        var data = try dpParseCSVFor(input, slug: slugErr)
        let column = dpSopt(input, "column", data.headers.first ?? "")
        guard let colIdx = data.headers.firstIndex(of: column) else {
            throw inv("Column \"\(column)\" does not exist.")
        }
        let splitBy = dpSopt(input, "splitBy", ",")
        let partsOpt = Int(dpNopt(input, "parts", 0))
        func splitParts(_ s: String) -> [String] {
            if splitBy.isEmpty { return s.map { String($0) } }
            var out: [String] = []
            var cur = ""
            var idx = s.startIndex
            while idx < s.endIndex {
                if s[idx...].hasPrefix(splitBy) {
                    out.append(cur); cur = ""
                    idx = s.index(idx, offsetBy: splitBy.count)
                } else {
                    cur.append(s[idx]); idx = s.index(after: idx)
                }
            }
            out.append(cur)
            return out
        }
        let maxParts = max(1, data.rows.map { splitParts($0[colIdx]).count }.max() ?? 1)
        let count = partsOpt > 0 ? partsOpt : maxParts
        let names = (0..<count).map { "\(column)_\($0 + 1)" }
        var newHeaders = data.headers
        newHeaders.insert(contentsOf: names, at: colIdx + 1)
        var newRows: [[String]] = []
        for row in data.rows {
            let parts = splitParts(row[colIdx])
            var r = row
            r.insert(contentsOf: (0..<count).map { $0 < parts.count ? parts[$0] : "" }, at: colIdx + 1)
            newRows.append(r)
        }
        data.headers = newHeaders; data.rows = newRows
        return dpOut(dpCSVText(data), kind: .table)

    case "csv-merge-columns":
        var data = try dpParseCSVFor(input, slug: slugErr)
        let wanted = dpSopt(input, "columns", "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { data.headers.contains($0) }
        if wanted.count < 2 {
            throw inv("Select at least two existing columns to merge.")
        }
        let target = dpSopt(input, "target", wanted.joined(separator: "_"))
        let sep = dpSopt(input, "separator", " ")
        let mergeIdx = wanted.map { data.headers.firstIndex(of: $0)! }
        let keepIdx = data.headers.indices.filter { !wanted.contains(data.headers[$0]) }
        var newHeaders = keepIdx.map { data.headers[$0] }
        newHeaders.append(target)
        var newRows: [[String]] = []
        for row in data.rows {
            var r = keepIdx.map { row[$0] }
            r.append(mergeIdx.map { row[$0] }.joined(separator: sep))
            newRows.append(r)
        }
        data.headers = newHeaders; data.rows = newRows
        return dpOut(dpCSVText(data), kind: .table)

    case "csv-sort-filter":
        var data = try dpParseCSVFor(input, slug: slugErr)
        let query = dpSopt(input, "query", "")
        if !query.isEmpty {
            let q = query.lowercased()
            data.rows = data.rows.filter { row in row.contains { $0.lowercased().contains(q) } }
        }
        let filterColumn = dpSopt(input, "column", "")
        let filterValue = dpSopt(input, "value", "")
        if !filterColumn.isEmpty && !filterValue.isEmpty {
            guard let ci = data.headers.firstIndex(of: filterColumn) else {
                throw inv("Column \"\(filterColumn)\" does not exist.")
            }
            let v = filterValue.lowercased()
            data.rows = data.rows.filter { $0[ci].lowercased().contains(v) }
        }
        let sortColumn = dpSopt(input, "sortBy", "")
        if !sortColumn.isEmpty {
            guard let ci = data.headers.firstIndex(of: sortColumn) else {
                throw inv("Column \"\(sortColumn)\" does not exist.")
            }
            let numeric = data.rows.allSatisfy { dpJSNumber($0[ci])?.isFinite ?? false }
            let descending = dpBopt(input, "descending", false)
            data.rows.sort { a, b in
                let cmp: Double
                if numeric {
                    cmp = (dpJSNumber(a[ci]) ?? 0) - (dpJSNumber(b[ci]) ?? 0)
                } else {
                    cmp = a[ci] == b[ci] ? 0 : (a[ci] < b[ci] ? -1 : 1)
                }
                return descending ? cmp > 0 : cmp < 0
            }
        }
        return dpOut(dpCSVText(data), kind: .table, metadata: dpMeta([("rows", Double(data.rows.count))]))

    case "csv-to-json":
        let data = try dpParseCSVFor(input, slug: slugErr)
        let text = dpStringify(.array(dpRowsAsObjects(data)), dpIndentOption(input))
        return dpOut(text, kind: .code, metadata: dpMeta([("records", Double(data.rows.count))]))

    case "csv-to-sql":
        let data = try dpParseCSVFor(input, slug: slugErr)
        let dialect = dpSopt(input, "dialect", "postgres")
        let table = dpSopt(input, "table", "data")
        let body = try dpInserts(headers: data.headers, rows: data.rows, table: table, dialect: dialect, slug: slugErr)
        let parts: [String] = dpBopt(input, "createTable", false)
            ? [dpCreateTable(headers: data.headers, table: table, dialect: dialect), body] : [body]
        let text = parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        if text.isEmpty { throw inv("No data rows to convert to SQL.") }
        return dpOut(text, kind: .code, metadata: dpMeta([("statements", Double(data.rows.count))]))

    case "csv-to-tsv":
        let data = try dpParseCSVFor(input, slug: slugErr)
        return dpOut(dpCSVText(data, delimiter: "\t"), kind: .table)

    case "tsv-to-csv":
        let textIn = try dpRequiredText(input, slug: slugErr)
        let fromDelim: Character
        if dpHasOpt(input, "from") {
            fromDelim = dpInputDelimiter(input, key: "from", fallback: ",", text: textIn)
        } else {
            fromDelim = "\t"
        }
        let data = try dpParseCSV(textIn, slug: slugErr, delimiter: fromDelim, hasHeader: !dpHasHeaderFalse(input))
        let toRaw = dpSopt(input, "to", ",")
        let outDelim: Character = (toRaw == "tab" || toRaw == "\t") ? "\t" : ","
        return dpOut(dpCSVText(data, delimiter: outDelim), kind: .table)

    case "csv-delimiter-converter":
        let textIn = try dpRequiredText(input, slug: slugErr)
        let fromDelim: Character
        if dpHasOpt(input, "from") {
            fromDelim = dpInputDelimiter(input, key: "from", fallback: ",", text: textIn)
        } else if dpHasOpt(input, "delimiter") {
            fromDelim = dpInputDelimiter(input, key: "delimiter", fallback: ",", text: textIn)
        } else {
            fromDelim = dpDetectDelimiter(textIn)
        }
        let data = try dpParseCSV(textIn, slug: slugErr, delimiter: fromDelim, hasHeader: !dpHasHeaderFalse(input))
        let outDelim: Character = dpHasOpt(input, "to") ? dpOutputDelimiter(input, key: "to", fallback: ",") : ";"
        return dpOut(dpCSVText(data, delimiter: outDelim), kind: .table)

    case "csv-validator":
        let data = try dpParseCSVFor(input, slug: slugErr)
        var issues: [String] = []
        var counts: [String: Int] = [:]
        var countOrder: [String] = []
        for h in data.headers {
            if counts[h] == nil { countOrder.append(h) }
            counts[h, default: 0] += 1
        }
        for h in countOrder where counts[h]! > 1 {
            issues.append("Duplicate header \"\(h)\" (\(counts[h]!) times).")
        }
        issues.append(contentsOf: data.errors)
        let emptyRows = data.rows.filter { row in row.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }.count
        if emptyRows > 0 { issues.append("\(emptyRows) empty row(s).") }
        let text = issues.isEmpty ? "CSV is valid." : issues.joined(separator: "\n")
        return dpOut(text, metadata: dpMeta([("valid", issues.isEmpty ? 1 : 0), ("issues", Double(issues.count))]))

    case "csv-formatter":
        var data = try dpParseCSVFor(input, slug: slugErr)
        data.rows = data.rows.map { $0.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        let outDelim = dpOutputDelimiter(input, key: "to", fallback: ",")
        let text = dpCSVText(headers: data.headers, rows: data.rows, delimiter: outDelim, quoteAll: dpBopt(input, "quoteAll", false))
        return dpOut(text, kind: .table)

    // MARK: JSON family
    case "json-studio":
        let text = try dpRequiredText(input, slug: slugErr)
        let value = dpMaybeSorted(try dpParseJSONOrThrow(text, slug: slugErr), input)
        let pretty = dpStringify(value, dpIndentOption(input))
        return dpOut(pretty, kind: .code, metadata: dpMeta([("bytes", Double(text.utf8.count))]))

    case "json-formatter":
        let value0 = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let value = dpMaybeSorted(value0, input)
        _ = value
        let text: String
        if dpBopt(input, "minify", false) {
            text = dpStringifyCompact(value)
        } else {
            text = dpStringify(value, dpIndentOption(input))
        }
        return dpOut(text, kind: .code, metadata: dpMeta([("characters", Double(text.count))]))

    case "json-validator":
        let text = try dpRequiredText(input, slug: slugErr)
        switch dpParseJSON(text) {
        case .failure(let e):
            return dpOut("Invalid JSON at line \(e.line), column \(e.column): \(e.message)",
                         metadata: dpMeta([("valid", 0), ("line", Double(e.line)), ("column", Double(e.column))]))
        case .success:
            return dpOut("Valid JSON.", metadata: dpMeta([("valid", 1)]))
        }

    case "json-viewer":
        let value = dpMaybeSorted(try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr), input)
        func render(_ node: DPValue) -> String {
            switch node {
            case .object(let pairs):
                let body = pairs.map { (k, v) -> String in
                    let kindLabel: String
                    if case .array = v { kindLabel = "array" } else { kindLabel = "object" }
                    return "<li><details><summary>\(dpEscapeHTML(k)) <small>(\(kindLabel))</small></summary>\(render(v))</details></li>"
                }.joined()
                return "<ul>\(body)</ul>"
            case .array(let a):
                let body = a.enumerated().map { (idx, v) -> String in
                    let kindLabel: String
                    if case .array = v { kindLabel = "array" } else { kindLabel = "object" }
                    return "<li><details><summary>\(idx) <small>(\(kindLabel))</small></summary>\(render(v))</details></li>"
                }.joined()
                return "<ul>\(body)</ul>"
            default:
                return "<code>\(dpEscapeHTML(dpStringifyCompact(node)))</code>"
            }
        }
        let html = "<div class=\"dsh-json-tree\">\(render(value))</div>"
        let text = dpStringify(value, .spaces(2))
        return ToolOutput(text: text, preview: PreviewPayload(kind: .html, text: html))

    case "json-schema":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let text = dpStringify(dpInferSchema(value), .spaces(2))
        return dpOut(text, kind: .code)

    case "json-diff":
        let left = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let right = try dpParseJSONOrThrow(try dpSecondText(input, slug: slugErr), slug: slugErr)
        var rows: [DPDiffRow] = []
        dpJsonDiff(left, right, rows: &rows)
        let text = rows.map { r -> String in
            switch r.type {
            case "added": return "ADDED \(r.path): \(dpStringifyCompact(r.right ?? .null))"
            case "removed": return "REMOVED \(r.path): \(dpStringifyCompact(r.left ?? .null))"
            default: return "CHANGED \(r.path): \(dpStringifyCompact(r.left ?? .null)) -> \(dpStringifyCompact(r.right ?? .null))"
            }
        }.joined(separator: "\n")
        return dpOut(text.isEmpty ? "Documents are identical." : text, kind: .diff, metadata: dpMeta([("changes", Double(rows.count))]))

    case "json-minifier":
        let value0 = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let value = dpMaybeSorted(value0, input)
        let before = dpStringify(value, .spaces(2))
        let text = dpStringifyCompact(value)
        let saved = max(0, before.utf8.count - text.utf8.count)
        return dpOut(text, kind: .code, metadata: dpMeta([("beforeBytes", Double(before.utf8.count)), ("afterBytes", Double(text.utf8.count)), ("savedBytes", Double(saved))]))

    case "json-sort-keys":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let text = dpStringify(dpSortKeys(value), dpIndentOption(input))
        return dpOut(text, kind: .code)

    case "json-flatten":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let flat = dpFlattenValue(value)
        return dpOut(dpStringify(flat, .spaces(2)), kind: .code)

    case "json-unflatten":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        guard case .object = value else {
            throw inv("JSON Unflatten needs an object with dot-path keys.")
        }
        return dpOut(dpStringify(dpUnflatten(value), dpIndentOption(input)), kind: .code)

    case "json-escape":
        let text = try dpRequiredText(input, slug: slugErr)
        return dpOut(dpJSONString(text))

    case "json-unescape":
        let text = try dpRequiredText(input, slug: slugErr)
        switch dpParseJSON(text) {
        case .success(.string(let s)):
            return dpOut(s)
        case .success:
            throw inv("Invalid JSON string literal: The JSON literal is not a string.")
        case .failure(let e):
            throw inv("Invalid JSON string literal: Invalid JSON at line \(e.line), column \(e.column): \(e.message)")
        }

    case "json-path":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let path = dpSopt(input, "path", "$")
        let matches = try dpJsonPath(value, path, slug: slugErr)
        return dpOut(dpStringify(.array(matches), .spaces(2)), kind: .code, metadata: dpMeta([("matches", Double(matches.count))]))

    case "json-to-typescript":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let text = dpJsonToTypeScript(value, rootName: dpSopt(input, "rootName", "Root"))
        return dpOut(text, kind: .code)

    case "json-to-csv":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let (headers, rows) = try dpFlattendedTable(value, slug: slugErr, message: "JSON to CSV needs an array of objects.")
        let delim = dpOutputDelimiter(input, key: "delimiter", fallback: ",")
        let text = dpCSVText(headers: headers, rows: rows, delimiter: delim)
        return dpOut(text, kind: .table, metadata: dpMeta([("records", Double(rows.count)), ("columns", Double(headers.count))]))

    case "json-to-sql":
        let value = try dpParseJSONOrThrow(try dpRequiredText(input, slug: slugErr), slug: slugErr)
        let (headers, rows) = try dpFlattendedTable(value, slug: slugErr, message: "JSON to SQL needs an array of objects.", nullAsEmpty: true)
        let dialect = dpSopt(input, "dialect", "postgres")
        let table = dpSopt(input, "table", "data")
        let text = try dpInserts(headers: headers, rows: rows, table: table, dialect: dialect, slug: slugErr)
        if text.isEmpty { throw inv("JSON to SQL needs an array of objects.") }
        return dpOut(text, kind: .code, metadata: dpMeta([("statements", Double(rows.count))]))

    case "yaml-json":
        let text = try dpRequiredText(input, slug: slugErr)
        let direction = dpSopt(input, "direction", "auto")
        let trimmedHead = text.drop(while: { $0.isWhitespace })
        let result: String
        if direction == "json-to-yaml" || (direction == "auto" && (trimmedHead.first == "[" || trimmedHead.first == "{")) {
            let value = try dpParseJSONOrThrow(text, slug: slugErr)
            result = dpYAMLStringify(value)
        } else {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // yaml package parses empty input as null; web then stringifies null.
                result = dpStringify(.null, dpIndentOption(input))
            } else {
                let value = try dpParseYAML(text, slug: slugErr)
                result = dpStringify(value, dpIndentOption(input))
            }
        }
        return dpOut(result, kind: .code)

    // MARK: Statistics
    case "statistics-calculator":
        let values = try dpNumbersFrom(input, slug: slugErr)
        let s = dpStats(values)
        var lines: [String] = []
        let entries: [(String, Double)] = [
            ("count", Double(s.count)), ("mean", s.mean), ("median", s.median),
            ("min", s.min), ("max", s.max), ("range", s.range),
            ("variancePopulation", s.variancePopulation), ("varianceSample", s.varianceSample),
            ("stdDevPopulation", s.stdDevPopulation), ("stdDevSample", s.stdDevSample),
            ("q1", s.q1), ("q2", s.q2), ("q3", s.q3), ("iqr", s.iqr),
        ]
        for (k, v) in entries {
            if k == "count" {
                lines.append("\(k): \(s.count)")
            } else {
                lines.append("\(k): \(dpJSNumberString(dpRound4(v)))")
            }
        }
        return dpOut(lines.joined(separator: "\n"), metadata: dpMeta([("count", Double(s.count))]))

    case "standard-deviation":
        let s = dpStats(try dpNumbersFrom(input, slug: slugErr))
        let text = "Sample standard deviation: \(dpJSNumberString(s.stdDevSample))\nPopulation standard deviation: \(dpJSNumberString(s.stdDevPopulation))\nSample variance: \(dpJSNumberString(s.varianceSample))\nPopulation variance: \(dpJSNumberString(s.variancePopulation))"
        return dpOut(text, metadata: dpMeta([("count", Double(s.count)), ("stdDevSample", s.stdDevSample), ("stdDevPopulation", s.stdDevPopulation)]))

    case "percentile-calculator":
        let values = try dpNumbersFrom(input, slug: slugErr)
        let s = dpStats(values)
        var lines = ["Q1: \(dpJSNumberString(s.q1))", "Q2: \(dpJSNumberString(s.q2))", "Q3: \(dpJSNumberString(s.q3))", "IQR: \(dpJSNumberString(s.iqr))"]
        for p in [10, 20, 25, 30, 40, 50, 60, 70, 75, 80, 90, 95, 99] {
            lines.append("P\(p): \(dpJSNumberString(dpQuantile(s.sorted, Double(p) / 100)))")
        }
        return dpOut(lines.joined(separator: "\n"), metadata: dpMeta([("count", Double(s.count)), ("q1", s.q1), ("q3", s.q3)]))

    // MARK: Mock
    case "mock-data-generator":
        let records = dpMockRecords(input, defaultFields: dpUserFields)
        return try dpMockOutput(input, records: records, slug: slugErr)
    case "mock-csv":
        var fields = dpUserFields
        if case .string(let s) = input.options.values["columns"], !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields = s.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        } else if case .list(let list) = input.options.values["columns"], !list.isEmpty {
            fields = list
        }
        if fields.isEmpty { throw inv("No columns supplied for mock CSV.") }
        // kind forced to custom by using defaultFields=fields and kind != orders:
        // dpMockRecords reads kind from options; neutralize by copying input with kind=custom.
        var customOpts = input.options
        customOpts.set("kind", .string("custom"))
        let customInput = ToolInput(slug: input.slug, text: input.text, files: input.files, options: customOpts, locale: input.locale)
        let records = dpMockRecords(customInput, defaultFields: fields)
        let rows = records.map { rec in fields.map { dpJSString(rec.get($0) ?? .null) } }
        let text = dpCSVText(headers: fields, rows: rows)
        return dpOut(text, kind: .table, metadata: dpMeta([("records", Double(records.count)), ("columns", Double(fields.count))]))

    default:
        throw EngineError.unsupported(slug: slugErr, reason: "This tool is not available in the native app yet.")
    }
}

func dpFlattendedTable(_ value: DPValue, slug: String, message: String, nullAsEmpty: Bool = false) throws -> (headers: [String], rows: [[String]]) {
    let arr: [DPValue]
    if case .array(let a) = value { arr = a } else { arr = [value] }
    func isObj(_ v: DPValue) -> Bool { if case .object = v { return true }; return false }
    if arr.isEmpty || arr.contains(where: { !isObj($0) }) {
        throw EngineError.invalidInput(slug: slug, message: message)
    }
    let flat = arr.map(dpFlattenValue)
    var headers: [String] = []
    for f in flat {
        if case .object(let p) = f {
            for (k, _) in p where !headers.contains(k) { headers.append(k) }
        }
    }
    if headers.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: message)
    }
    let rows: [[String]] = flat.map { f in headers.map { h -> String in
        guard let v = f.get(h) else { return "" }
        if nullAsEmpty && v == .null { return "" }
        return dpJSString(v)
    } }
    return (headers, rows)
}

func dpMockOutput(_ input: ToolInput, records: [DPValue], slug: String) throws -> ToolOutput {
    let format = dpSopt(input, "format", "json")
    if format == "csv" {
        guard case .object(let first) = records.first else { return dpOut("") }
        let headers = first.map { $0.0 }
        let rows = records.map { rec in headers.map { dpJSString(rec.get($0) ?? .null) } }
        return dpOut(dpCSVText(headers: headers, rows: rows), kind: .table, metadata: dpMeta([("records", Double(records.count))]))
    }
    if format == "sql" {
        guard case .object(let first) = records.first else { throw EngineError.invalidInput(slug: slug, message: "No records.") }
        let headers = first.map { $0.0 }
        let rows = records.map { rec in headers.map { dpJSString(rec.get($0) ?? .null) } }
        let text = try dpInserts(headers: headers, rows: rows, table: dpSopt(input, "table", "data"), dialect: "postgres", slug: slug)
        return dpOut(text, kind: .code, metadata: dpMeta([("records", Double(records.count))]))
    }
    if format == "typescript" {
        return dpOut(dpJsonToTypeScript(.array(records), rootName: "Record"), kind: .code)
    }
    let text = dpStringify(.array(records), dpIndentOption(input))
    return dpOut(text, kind: .code, metadata: dpMeta([("records", Double(records.count))]))
}

func dpRegexMatch(_ s: String, _ pattern: String) -> Bool {
    guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
    let range = NSRange(s.startIndex..., in: s)
    return re.firstMatch(in: s, range: range) != nil
}

func dpRunCSVChart(_ input: ToolInput, slug: String) throws -> ToolOutput {
    let textIn = try dpRequiredText(input, slug: slug)
    // Surface parseChartInput also accepts JSON array/object text.
    var headers: [String] = []
    var rows: [[String]] = []
    let head = textIn.drop(while: { $0.isWhitespace })
    var usedJSON = false
    if head.first == "[" || head.first == "{" {
        if case .success(let parsed) = dpParseJSON(String(head)) {
            let arr: [DPValue] = if case .array(let a) = parsed { a } else { [parsed] }
            let objs = arr.filter { if case .object = $0 { true } else { false } }
            if !objs.isEmpty {
                usedJSON = true
                for o in objs {
                    if case .object(let p) = o {
                        for (k, _) in p where !headers.contains(k) { headers.append(k) }
                    }
                }
                rows = objs.map { o in headers.map { h in
                    guard let v = o.get(h), v != .null else { return "" }
                    return dpJSString(v)
                } }
            }
        }
    }
    if !usedJSON {
        let data = try dpParseCSVFor(input, slug: slug)
        headers = data.headers
        rows = data.rows
    }
    guard !headers.isEmpty else {
        throw EngineError.invalidInput(slug: slug, message: "The CSV needs at least two columns to chart.")
    }
    let type = dpSopt(input, "chart", "bar")
    let xOpt = dpSopt(input, "x", "")
    let yOpt = dpSopt(input, "y", "")
    let xCol = headers.contains(xOpt) ? xOpt : (headers.first ?? "")
    var yCol = yOpt
    if !headers.contains(yCol) {
        // surface numericCols: non-empty trim and finite Number
        yCol = ""
        for h in headers {
            let hi = headers.firstIndex(of: h)!
            if rows.contains(where: { row in
                let v = row[hi]
                return !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (dpJSNumber(v)?.isFinite ?? false)
            }) { yCol = h; break }
        }
        if yCol.isEmpty { yCol = headers.count > 1 ? headers[1] : (headers.first ?? "") }
    }
    if xCol.isEmpty || yCol.isEmpty {
        throw EngineError.invalidInput(slug: slug, message: "The CSV needs at least two columns to chart.")
    }
    let xi = headers.firstIndex(of: xCol)!
    let yi = headers.firstIndex(of: yCol)!
    let sliced = Array(rows.prefix(50))
    let points: [(label: String, value: Double)] = sliced.enumerated().map { (idx, row) in
        (label: row[xi].isEmpty ? "#\(idx + 1)" : row[xi], value: dpJSNumber(row[yi]) ?? 0)
    }
    let titleOpt = dpSopt(input, "title", "")
    let title = titleOpt.isEmpty ? "\(yCol) by \(xCol)" : titleOpt
    let svg = dpRenderChart(type: type, points: points, title: title)
    let pointsJSON = dpStringifyCompact(.array(points.map {
        .object([("label", .string($0.label)), ("value", .number($0.value))])
    }))
    let tableText = dpCSVText(headers: [xCol, yCol], rows: sliced.enumerated().map { (idx, row) in
        [row[xi].isEmpty ? "#\(idx + 1)" : row[xi], dpJSNumberString(dpJSNumber(row[yi]) ?? 0)]
    })
    var meta: [String: MetadataValue] = [
        "points": .number(Double(points.count)),
        "type": .string(type),
        "x": .string(xCol),
        "y": .string(yCol),
        "data": .string(pointsJSON),
        "table": .string(tableText),
    ]
    _ = meta
    meta["caption"] = .string("\(type) chart")
    return ToolOutput(
        text: svg,
        preview: PreviewPayload(kind: .chart, text: svg, caption: "\(type) chart"),
        metadata: meta)
}
