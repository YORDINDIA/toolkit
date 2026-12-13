import Foundation

// Ordered JSON value. Numbers are stored as Double to match the web
// parser, which converts with Number(...) (big integers lose precision
// exactly as in JavaScript, and -0 stringifies as 0).
enum DPValue: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([DPValue])
    case object([(String, DPValue)])

    static func == (a: DPValue, b: DPValue) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case (.bool(let x), .bool(let y)): return x == y
        case (.number(let x), .number(let y)): return x == y
        case (.string(let x), .string(let y)): return x == y
        case (.array(let x), .array(let y)): return x == y
        case (.object(let x), .object(let y)):
            if x.count != y.count { return false }
            for i in x.indices where x[i].0 != y[i].0 || x[i].1 != y[i].1 { return false }
            return true
        default: return false
        }
    }

    var isObject: Bool { if case .object = self { return true }; return false }
    func get(_ key: String) -> DPValue? {
        if case .object(let pairs) = self {
            for (k, v) in pairs where k == key { return v }
        }
        return nil
    }
    mutating func set(_ key: String, _ value: DPValue) {
        if case .object(var pairs) = self {
            if let i = pairs.firstIndex(where: { $0.0 == key }) { pairs[i].1 = value }
            else { pairs.append((key, value)) }
            self = .object(pairs)
        }
    }
}

func dpObject(_ pairs: [(String, DPValue)]) -> DPValue {
    var v = DPValue.object([])
    for (k, val) in pairs { v.set(k, val) }
    return v
}

// JS Object.is for primitives (distinguishes -0 from 0).
func dpSamePrimitive(_ a: DPValue, _ b: DPValue) -> Bool {
    switch (a, b) {
    case (.number(let x), .number(let y)): return x.bitPattern == y.bitPattern
    default: return a == b
    }
}

// MARK: - JS number formatting

func dpJSNumberString(_ d: Double) -> String {
    if d.isNaN { return "NaN" }
    if d.isInfinite { return d > 0 ? "Infinity" : "-Infinity" }
    if d == 0 { return "0" }
    let neg = d < 0
    let desc = String(abs(d))
    // Parse Swift's shortest description into digit string s and power,
    // value = s * 10^power, then render per ECMAScript Number::toString.
    var mantissa = desc
    var expPart = 0
    if let e = desc.firstIndex(of: "e") {
        mantissa = String(desc[..<e])
        expPart = Int(desc[desc.index(after: e)...]) ?? 0
    }
    var intPart = mantissa
    var fracPart = ""
    if let dot = mantissa.firstIndex(of: ".") {
        intPart = String(mantissa[..<dot])
        fracPart = String(mantissa[mantissa.index(after: dot)...])
    }
    var digits = intPart + fracPart
    var power = expPart - fracPart.count
    while digits.hasPrefix("0") && digits.count > 1 { digits.removeFirst() }
    while digits.count > 1 && digits.hasSuffix("0") {
        digits.removeLast()
        power += 1
    }
    let k = digits.count
    let n = k + power
    let s = digits
    var out: String
    if k <= n && n <= 21 {
        out = s + String(repeating: "0", count: n - k)
    } else if 0 < n && n <= 21 {
        out = String(s.prefix(n)) + "." + String(s.suffix(k - n))
    } else if -6 < n && n <= 0 {
        out = "0." + String(repeating: "0", count: -n) + s
    } else if k == 1 {
        out = s + "e" + (n - 1 >= 0 ? "+" : "") + String(n - 1)
    } else {
        out = String(s.prefix(1)) + "." + String(s.suffix(k - 1)) + "e" + (n - 1 >= 0 ? "+" : "") + String(n - 1)
    }
    return neg ? "-" + out : out
}

func dpJSONString(_ s: String) -> String {
    var out = "\""
    for scalar in s.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        case "\u{08}": out += "\\b"
        case "\u{0C}": out += "\\f"
        default:
            if scalar.value < 0x20 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    return out + "\""
}

enum DPIndent: Equatable {
    case compact
    case spaces(Int)
    case tab
}

func dpStringify(_ v: DPValue, _ indent: DPIndent) -> String {
    switch indent {
    case .compact: return dpStringifyCompact(v)
    case .spaces(let n): return dpStringifyPretty(v, unit: String(repeating: " ", count: n), level: 0)
    case .tab: return dpStringifyPretty(v, unit: "\t", level: 0)
    }
}

func dpStringifyCompact(_ v: DPValue) -> String {
    switch v {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let d): return d.isFinite ? dpJSNumberString(d) : "null"
    case .string(let s): return dpJSONString(s)
    case .array(let a): return "[" + a.map(dpStringifyCompact).joined(separator: ",") + "]"
    case .object(let p):
        return "{" + p.map { dpJSONString($0.0) + ":" + dpStringifyCompact($0.1) }.joined(separator: ",") + "}"
    }
}

func dpStringifyPretty(_ v: DPValue, unit: String, level: Int) -> String {
    switch v {
    case .array(let a):
        if a.isEmpty { return "[]" }
        let pad = String(repeating: unit, count: level + 1)
        let close = String(repeating: unit, count: level)
        let inner = a.map { pad + dpStringifyPretty($0, unit: unit, level: level + 1) }.joined(separator: ",\n")
        return "[\n" + inner + "\n" + close + "]"
    case .object(let p):
        if p.isEmpty { return "{}" }
        let pad = String(repeating: unit, count: level + 1)
        let close = String(repeating: unit, count: level)
        let inner = p.map { pad + dpJSONString($0.0) + ": " + dpStringifyPretty($0.1, unit: unit, level: level + 1) }.joined(separator: ",\n")
        return "{\n" + inner + "\n" + close + "}"
    default:
        return dpStringifyCompact(v)
    }
}

func dpJSString(_ v: DPValue) -> String {
    switch v {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let d): return dpJSNumberString(d)
    case .string(let s): return s
    case .array(let a): return a.map(dpJSString).joined(separator: ",")
    case .object: return "[object Object]"
    }
}

// JS Number(string)
func dpJSNumber(_ s: String) -> Double? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return 0 }
    if t == "Infinity" || t == "+Infinity" { return .infinity }
    if t == "-Infinity" { return -.infinity }
    if t.hasPrefix("0x") || t.hasPrefix("0X") {
        return UInt64(t.dropFirst(2), radix: 16).map { Double($0) }
    }
    if t.hasPrefix("0b") || t.hasPrefix("0B") {
        return UInt64(t.dropFirst(2), radix: 2).map { Double($0) }
    }
    if t.hasPrefix("0o") || t.hasPrefix("0O") {
        return UInt64(t.dropFirst(2), radix: 8).map { Double($0) }
    }
    // Swift accepts "inf"/"infinity" spellings JS rejects; gate on decimal form.
    var idx = t.startIndex
    if idx < t.endIndex && (t[idx] == "+" || t[idx] == "-") { idx = t.index(after: idx) }
    guard idx < t.endIndex else { return nil }
    var sawDigit = false, sawDot = false, sawExp = false
    while idx < t.endIndex {
        let c = t[idx]
        if c >= "0" && c <= "9" { sawDigit = true }
        else if c == "." && !sawDot && !sawExp { sawDot = true }
        else if (c == "e" || c == "E") && sawDigit && !sawExp {
            sawExp = true
            let n = t.index(after: idx)
            if n < t.endIndex && (t[n] == "+" || t[n] == "-") { idx = n }
        } else { return nil }
        idx = t.index(after: idx)
    }
    guard sawDigit else { return nil }
    return Double(t)
}

func dpEscapeHTML(_ s: String) -> String {
    var out = s.replacingOccurrences(of: "&", with: "&amp;")
    out = out.replacingOccurrences(of: "<", with: "&lt;")
    out = out.replacingOccurrences(of: ">", with: "&gt;")
    out = out.replacingOccurrences(of: "\"", with: "&quot;")
    out = out.replacingOccurrences(of: "'", with: "&#39;")
    return out
}

// MARK: - JSON parser (port of web helpers/shared.ts parseJson)

struct DPJsonError: Error {
    var line: Int
    var column: Int
    var message: String
    var index: Int
}

func dpJsonPosition(_ units: [UInt16], _ index: Int) -> (line: Int, column: Int) {
    var line = 1
    var col = 1
    var i = 0
    while i < min(index, units.count) {
        if units[i] == 10 { line += 1; col = 1 } else { col += 1 }
        i += 1
    }
    return (line, col)
}

func dpIsJSWhitespace(_ u: UInt16) -> Bool {
    switch u {
    case 9, 10, 11, 12, 13, 32, 160, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: return true
    case 0x2000...0x200A: return true
    default: return false
    }
}

final class DPJsonParser {
    let units: [UInt16]
    var i = 0
    init(_ text: String) { units = Array(text.utf16) }

    func fail(_ message: String, at: Int? = nil) -> DPJsonError {
        let at = at ?? i
        let pos = dpJsonPosition(units, at)
        return DPJsonError(line: pos.line, column: pos.column, message: message, index: at)
    }

    func peek() -> UInt16? { i < units.count ? units[i] : nil }

    func ws() {
        while i < units.count && dpIsJSWhitespace(units[i]) { i += 1 }
    }

    func str() throws -> String {
        guard peek() == 34 else { throw fail("Expected a string starting with a double quote.") }
        i += 1
        var out: [UInt16] = []
        while i < units.count {
            let ch = units[i]; i += 1
            if ch == 34 { return String(decoding: out, as: UTF16.self) }
            if ch == 92 {
                guard i < units.count else { throw fail("Unterminated escape sequence.", at: i - 1) }
                let esc = units[i]; i += 1
                if esc == 117 { // u
                    let hexUnits = units[i..<min(i + 4, units.count)]
                    let hex = String(decoding: hexUnits, as: UTF16.self)
                    let ok = hex.count == 4 && hex.allSatisfy { $0.isHexDigit }
                    guard ok else { throw fail("Invalid Unicode escape sequence.", at: i) }
                    out.append(UInt16(hex, radix: 16) ?? 0)
                    i += 4
                } else {
                    switch esc {
                    case 34: out.append(34)
                    case 92: out.append(92)
                    case 47: out.append(47)
                    case 98: out.append(8)
                    case 102: out.append(12)
                    case 110: out.append(10)
                    case 114: out.append(13)
                    case 116: out.append(9)
                    default:
                        let e = String(decoding: [esc], as: UTF16.self)
                        throw fail("Invalid escape sequence \"\\\(e)\".", at: i - 1)
                    }
                }
            } else if ch < 0x20 {
                throw fail("Unescaped control character in string.", at: i - 1)
            } else {
                out.append(ch)
            }
        }
        throw fail("Unterminated string.")
    }

    func num() throws -> Double {
        let start = i
        if peek() == 45 { i += 1 }
        if peek() == 48 {
            i += 1
        } else if let c = peek(), c >= 49 && c <= 57 {
            while let c = peek(), c >= 48 && c <= 57 { i += 1 }
        } else {
            throw fail("Expected a number.", at: start)
        }
        if peek() == 46 {
            i += 1
            guard let c = peek(), c >= 48 && c <= 57 else { throw fail("Expected digits after decimal point.", at: i) }
            while let c = peek(), c >= 48 && c <= 57 { i += 1 }
        }
        if let c = peek(), c == 101 || c == 69 {
            i += 1
            if let s = peek(), s == 43 || s == 45 { i += 1 }
            guard let c = peek(), c >= 48 && c <= 57 else { throw fail("Expected digits in exponent.", at: i) }
            while let c = peek(), c >= 48 && c <= 57 { i += 1 }
        }
        return Double(String(decoding: units[start..<i], as: UTF16.self)) ?? 0
    }

    func matches(_ word: String) -> Bool {
        let w = Array(word.utf16)
        guard i + w.count <= units.count else { return false }
        return Array(units[i..<(i + w.count)]) == w
    }

    func value() throws -> DPValue {
        ws()
        guard let ch = peek() else { throw fail("Unexpected end of JSON input.") }
        if ch == 123 { // {
            i += 1
            var obj = DPValue.object([])
            ws()
            if peek() == 125 { i += 1; return obj }
            while true {
                ws()
                let key = try str()
                ws()
                guard peek() == 58 else { throw fail("Expected ':' after object key.", at: i) }
                i += 1
                let v = try value()
                obj.set(key, v)
                ws()
                if peek() == 125 { i += 1; return obj }
                guard peek() == 44 else { throw fail("Expected ',' or '}' in object.", at: i) }
                i += 1
            }
        }
        if ch == 91 { // [
            i += 1
            var arr: [DPValue] = []
            ws()
            if peek() == 93 { i += 1; return .array(arr) }
            while true {
                arr.append(try value())
                ws()
                if peek() == 93 { i += 1; return .array(arr) }
                guard peek() == 44 else { throw fail("Expected ',' or ']' in array.", at: i) }
                i += 1
            }
        }
        if ch == 34 { return .string(try str()) }
        if ch == 116 && matches("true") { i += 4; return .bool(true) }
        if ch == 102 && matches("false") { i += 5; return .bool(false) }
        if ch == 110 && matches("null") { i += 4; return .null }
        if ch == 45 || (ch >= 48 && ch <= 57) { return .number(try num()) }
        let token = String(decoding: [ch], as: UTF16.self)
        throw fail("Unexpected token '\(token)'.")
    }

    func parse() throws -> DPValue {
        if units.isEmpty || String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw DPJsonError(line: 1, column: 1, message: "JSON input is empty.", index: 0)
        }
        let v = try value()
        ws()
        if i < units.count {
            let token = String(decoding: [units[i]], as: UTF16.self)
            throw fail("Unexpected trailing character '\(token)'.")
        }
        return v
    }
}

func dpParseJSON(_ text: String) -> Result<DPValue, DPJsonError> {
    do { return .success(try DPJsonParser(text).parse()) }
    catch let e as DPJsonError { return .failure(e) }
    catch { return .failure(DPJsonError(line: 1, column: 1, message: "\(error)", index: 0)) }
}

func dpParseJSONOrThrow(_ text: String, slug: String) throws -> DPValue {
    switch dpParseJSON(text) {
    case .success(let v): return v
    case .failure(let e):
        throw EngineError.invalidInput(slug: slug, message: "Invalid JSON at line \(e.line), column \(e.column): \(e.message)")
    }
}

// MARK: - Transformations

func dpFlatten(_ value: DPValue, prefix: String = "", out: inout [(String, DPValue)]) {
    if case .object(let pairs) = value {
        if pairs.isEmpty && !prefix.isEmpty {
            out.append((prefix, value)); return
        }
        for (key, child) in pairs {
            let path = prefix.isEmpty ? key : "\(prefix).\(key)"
            if case .object(let cp) = child, !cp.isEmpty {
                dpFlatten(child, prefix: path, out: &out)
            } else {
                out.append((path, child))
            }
        }
        if pairs.isEmpty && prefix.isEmpty {
            // root empty object: web loop adds nothing
        }
    } else {
        out.append((prefix, value))
    }
}

func dpFlattenValue(_ v: DPValue) -> DPValue {
    var out: [(String, DPValue)] = []
    dpFlatten(v, out: &out)
    return .object(out)
}

func dpUnflatten(_ value: DPValue) -> DPValue {
    guard case .object(let pairs) = value else { return .object([]) }
    var root = DPValue.object([])
    for (path, v) in pairs {
        let parts = path.split(separator: ".", omittingEmptySubsequences: true).map(String.init)
        if parts.isEmpty { continue }
        // walk with path of keys
        func setIn(_ node: inout DPValue, _ parts: [String], _ v: DPValue) {
            if parts.count == 1 { node.set(parts[0], v); return }
            var child = node.get(parts[0]) ?? .object([])
            if case .array = child { child = .object([]) }
            if case .object = child {} else { child = .object([]) }
            setIn(&child, Array(parts.dropFirst()), v)
            node.set(parts[0], child)
        }
        setIn(&root, parts, v)
    }
    return root
}

func dpSortKeys(_ v: DPValue) -> DPValue {
    switch v {
    case .array(let a): return .array(a.map(dpSortKeys))
    case .object(let p):
        let sorted = p.sorted { lhs, rhs in
            Array(lhs.0.utf16).lexicographicallyPrecedes(Array(rhs.0.utf16))
        }
        return .object(sorted.map { ($0.0, dpSortKeys($0.1)) })
    default: return v
    }
}

func dpInferSchema(_ v: DPValue) -> DPValue {
    switch v {
    case .null: return dpObject([("type", .string("null"))])
    case .bool: return dpObject([("type", .string("boolean"))])
    case .number: return dpObject([("type", .string("number"))])
    case .string: return dpObject([("type", .string("string"))])
    case .array(let a):
        return dpObject([("type", .string("array")), ("items", a.first.map(dpInferSchema) ?? .object([]))])
    case .object(let p):
        let props = p.map { ($0.0, dpInferSchema($0.1)) }
        return dpObject([
            ("type", .string("object")),
            ("properties", .object(props)),
            ("required", .array(p.map { .string($0.0) })),
        ])
    }
}

struct DPDiffRow {
    var path: String
    var type: String
    var left: DPValue?
    var right: DPValue?
}

func dpJsonDiff(_ left: DPValue, _ right: DPValue, prefix: String = "$", rows: inout [DPDiffRow]) {
    if case .object(let a) = left, case .object(let b) = right {
        for (k, av) in a {
            if let bv = right.get(k) {
                dpJsonDiff(av, bv, prefix: "\(prefix).\(k)", rows: &rows)
            } else {
                rows.append(DPDiffRow(path: "\(prefix).\(k)", type: "removed", left: av, right: nil))
            }
        }
        for (k, bv) in b where left.get(k) == nil {
            rows.append(DPDiffRow(path: "\(prefix).\(k)", type: "added", left: nil, right: bv))
        }
        return
    }
    if case .array(let a) = left, case .array(let b) = right {
        for idx in 0..<max(a.count, b.count) {
            if idx >= a.count {
                rows.append(DPDiffRow(path: "\(prefix)[\(idx)]", type: "added", left: nil, right: b[idx]))
            } else if idx >= b.count {
                rows.append(DPDiffRow(path: "\(prefix)[\(idx)]", type: "removed", left: a[idx], right: nil))
            } else {
                dpJsonDiff(a[idx], b[idx], prefix: "\(prefix)[\(idx)]", rows: &rows)
            }
        }
        return
    }
    if !dpSamePrimitive(left, right) {
        rows.append(DPDiffRow(path: prefix, type: "changed", left: left, right: right))
    }
}

// MARK: - JSONPath

func dpIsPathNameChar(_ c: Character) -> Bool {
    c.isLetter || c.isNumber || c == "_" || c == "$" || c == "-"
}

func dpPathTokens(_ path: String) -> [String] {
    var tokens: [String] = []
    let chars = Array(path)
    var i = 0
    func readName() -> String {
        var s = ""
        while i < chars.count && dpIsPathNameChar(chars[i]) { s.append(chars[i]); i += 1 }
        return s
    }
    while i < chars.count {
        if i + 1 < chars.count && chars[i] == "." && chars[i + 1] == "." {
            i += 2
            let name = readName()
            if !name.isEmpty { tokens.append(".." + name) }
        } else if chars[i] == "[" {
            // scan to matching ]
            var j = i + 1
            var inner = ""
            while j < chars.count && chars[j] != "]" { inner.append(chars[j]); j += 1 }
            if j < chars.count {
                let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == "*" {
                    tokens.append("[*]")
                } else if trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 2 {
                    tokens.append("key:" + String(trimmed.dropFirst().dropLast()))
                } else if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
                    tokens.append("key:" + String(trimmed.dropFirst().dropLast()))
                } else if !trimmed.isEmpty && trimmed.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
                    tokens.append("idx:" + trimmed)
                } else if !trimmed.isEmpty {
                    tokens.append("filter:" + trimmed)
                }
                i = j + 1
            } else {
                i = chars.count
            }
        } else if chars[i] == "." {
            i += 1
            let name = readName()
            if !name.isEmpty { tokens.append("key:" + name) }
        } else if dpIsPathNameChar(chars[i]) {
            let name = readName()
            tokens.append("key:" + name)
        } else {
            i += 1
        }
    }
    return tokens
}

func dpAssertValidJsonPath(_ path: String, slug: String) throws {
    if path.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(".") {
        throw EngineError.invalidInput(slug: slug, message: "JSONPath syntax error: trailing '.'.")
    }
    var depth = 0
    var quote: Character? = nil
    var lastSignificant: Character = " "
    let chars = Array(path)
    for (idx, ch) in chars.enumerated() {
        if let q = quote {
            if ch == q { quote = nil; lastSignificant = ch }
            continue
        }
        if ch == "'" || ch == "\"" { quote = ch; continue }
        if ch == "[" { depth += 1 }
        else if ch == "]" {
            if depth == 0 {
                throw EngineError.invalidInput(slug: slug, message: "JSONPath syntax error: unmatched ']' at position \(idx + 1).")
            }
            if lastSignificant == "[" {
                throw EngineError.invalidInput(slug: slug, message: "JSONPath syntax error: empty brackets [].")
            }
            depth -= 1
        }
        if !ch.isWhitespace { lastSignificant = ch }
    }
    if quote != nil {
        throw EngineError.invalidInput(slug: slug, message: "JSONPath syntax error: unterminated quote.")
    }
    if depth > 0 {
        throw EngineError.invalidInput(slug: slug, message: "JSONPath syntax error: unmatched '['. Close every '[' with ']'.")
    }
}

func dpJsonPath(_ doc: DPValue, _ path: String, slug: String) throws -> [DPValue] {
    if !path.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("$") {
        throw EngineError.invalidInput(slug: slug, message: "JSONPath must start with '$'.")
    }
    try dpAssertValidJsonPath(path, slug: slug)
    var current: [DPValue] = [doc]
    var tokens = dpPathTokens(path)
    if tokens.first == "key:$" { tokens.removeFirst() }
    for token in tokens {
        var next: [DPValue] = []
        if token.hasPrefix("..") {
            let name = String(token.dropFirst(2))
            func visit(_ node: DPValue) {
                switch node {
                case .object(let p):
                    for (k, v) in p {
                        if k == name { next.append(v) }
                        visit(v)
                    }
                case .array(let a):
                    for (idx, v) in a.enumerated() {
                        if String(idx) == name { next.append(v) }
                        visit(v)
                    }
                default: break
                }
            }
            for node in current { visit(node) }
        } else if token.hasPrefix("key:") {
            let key = String(token.dropFirst(4))
            if key == "*" {
                for node in current {
                    switch node {
                    case .array(let a): next.append(contentsOf: a)
                    case .object(let p): next.append(contentsOf: p.map { $0.1 })
                    default: break
                    }
                }
            } else {
                for node in current {
                    if let v = node.get(key) { next.append(v) }
                    else if case .array(let a) = node, let idx = Int(key), idx >= 0, idx < a.count { next.append(a[idx]) }
                }
            }
        } else if token.hasPrefix("idx:") {
            let index = Int(token.dropFirst(4)) ?? 0
            for node in current {
                if case .array(let a) = node, index < a.count { next.append(a[index]) }
            }
        } else if token == "[*]" {
            for node in current {
                switch node {
                case .array(let a): next.append(contentsOf: a)
                case .object(let p): next.append(contentsOf: p.map { $0.1 })
                default: break
                }
            }
        } else if token.hasPrefix("filter:") {
            let rawExpr = String(token.dropFirst(7))
            var expr = rawExpr
            if expr.hasPrefix("?") {
                expr = String(expr.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                if expr.hasPrefix("(") { expr = String(expr.dropFirst()) }
                if expr.hasPrefix("@") { expr = String(expr.dropFirst()) }
                expr = expr.trimmingCharacters(in: .whitespacesAndNewlines)
                if expr.hasSuffix(")") { expr = String(expr.dropLast()) }
            }
            expr = expr.trimmingCharacters(in: .whitespacesAndNewlines)
            // field is [\w$.]+
            var fEnd = expr.startIndex
            while fEnd < expr.endIndex {
                let c = expr[fEnd]
                if c.isLetter || c.isNumber || c == "_" || c == "$" || c == "." { fEnd = expr.index(after: fEnd) } else { break }
            }
            let field = String(expr[..<fEnd])
            var rest = String(expr[fEnd...]).trimmingCharacters(in: .whitespacesAndNewlines)
            var op = ""
            for cand in ["===", "!==", "==", "!=", ">=", "<=", ">", "<", "="] {
                if rest.hasPrefix(cand) { op = cand; rest = String(rest.dropFirst(cand.count)); break }
            }
            if field.isEmpty || op.isEmpty {
                throw EngineError.invalidInput(slug: slug, message: "Unsupported JSONPath filter \"\(expr)\".")
            }
            var rightText = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            if rightText.count >= 2 && (rightText.first == "'" || rightText.first == "\"") && rightText.last == rightText.first {
                rightText = String(rightText.dropFirst().dropLast())
            }
            for node in current {
                let entries: [DPValue]
                switch node {
                case .array(let a): entries = a
                case .object(let p): entries = p.map { $0.1 }
                default: entries = []
                }
                for item in entries {
                    let left: DPValue?
                    if field.hasPrefix(".") {
                        var cur: DPValue? = item
                        for k in String(field.dropFirst()).split(separator: ".") {
                            cur = cur?.get(String(k)) ?? (cur.flatMap { if case .array(let a) = $0, let ii = Int(k), ii >= 0, ii < a.count { a[ii] } else { nil } })
                            if cur == nil { break }
                        }
                        left = cur
                    } else {
                        left = item
                    }
                    let lt = left.map(dpJSString) ?? "undefined"
                    let rt = rightText
                    let ok: Bool
                    switch op {
                    case "===", "==", "=": ok = lt == rt
                    case "!==", "!=": ok = lt != rt
                    case ">": ok = (dpJSNumber(lt) ?? .nan) > (dpJSNumber(rt) ?? .nan)
                    case "<": ok = (dpJSNumber(lt) ?? .nan) < (dpJSNumber(rt) ?? .nan)
                    case ">=": ok = (dpJSNumber(lt) ?? .nan) >= (dpJSNumber(rt) ?? .nan)
                    default: ok = (dpJSNumber(lt) ?? .nan) <= (dpJSNumber(rt) ?? .nan)
                    }
                    if ok { next.append(item) }
                }
            }
        }
        current = next
    }
    return current
}

// MARK: - JSON to TypeScript

func dpTsType(_ value: DPValue, name: String, interfaces: inout [(String, String)], seen: inout Set<String>) -> String {
    switch value {
    case .null: return "null"
    case .bool: return "boolean"
    case .number: return "number"
    case .string: return "string"
    case .array(let a):
        if a.isEmpty { return "unknown[]" }
        return dpTsType(a[0], name: name, interfaces: &interfaces, seen: &seen) + "[]"
    case .object(let p):
        let key = name.filter { $0.isLetter || $0.isNumber || $0 == "_" }
        let ifaceName = key.isEmpty ? "Anonymous" : key
        if seen.contains(ifaceName) { return ifaceName }
        seen.insert(ifaceName)
        let placeholderIndex = interfaces.count
        interfaces.append((ifaceName, ""))
        let lines = p.map { (k, v) -> String in
            let clean = (k.first.map { $0.isLetter || $0 == "_" || $0 == "$" } ?? false) &&
                        k.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }
                        ? k : dpJSONString(k)
            let childName = k.isEmpty ? "" : String(k.prefix(1)).uppercased() + String(k.dropFirst())
            let t = dpTsType(v, name: childName, interfaces: &interfaces, seen: &seen)
            return "  \(clean): \(t);"
        }.joined(separator: "\n")
        interfaces[placeholderIndex].1 = "export interface \(ifaceName) {\n" + lines + "\n}"
        return ifaceName
    }
}

func dpJsonToTypeScript(_ value: DPValue, rootName: String = "Root") -> String {
    var interfaces: [(String, String)] = []
    var seen = Set<String>()
    _ = dpTsType(value, name: rootName, interfaces: &interfaces, seen: &seen)
    return interfaces.map { $0.1 }.joined(separator: "\n\n") + "\n"
}
