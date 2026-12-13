import Foundation

// YAML subset: block mappings/sequences, flow collections, quoted and plain
// scalars, block scalars. Anchors, aliases, tags, and merge keys throw
// `unsupported` (the web `yaml` package would resolve them; the native
// formatter deliberately does not).

enum DcYAMLScalar: Equatable {
    case null
    case bool(Bool)
    case int(String)
    case float(Double)
    case string(String)
}

indirect enum DcYAMLNode {
    case scalar(DcYAMLScalar)
    case seq([DcYAMLNode])
    case map([(String, DcYAMLNode)])
}

struct DcYAMLError: Error { var message: String }

final class DcYAMLParser {
    let slug: String
    var lines: [String]
    var pos = 0

    init(slug: String, text: String) {
        self.slug = slug
        self.lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Note: \r\n line endings leave a trailing \r; strip it.
        self.lines = self.lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }

    func fail(_ message: String) -> DcYAMLError { DcYAMLError(message: message) }

    func unsupported(_ construct: String) -> EngineError {
        .unsupported(slug: slug,
                     reason: "YAML anchors, aliases, and tags are not supported by the native formatter (found \(construct)).")
    }

    func isBlankOrComment(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || t.hasPrefix("#")
    }

    func indentOf(_ line: String) throws -> Int {
        var count = 0
        for c in line {
            if c == " " { count += 1 }
            else if c == "\t" { throw fail("tabs are not allowed as indentation") }
            else { break }
        }
        return count
    }

    /// Index of the next meaningful line at or after `from`.
    func nextMeaningful(from start: Int) -> Int? {
        var i = start
        while i < lines.count {
            if !isBlankOrComment(lines[i]) { return i }
            i += 1
        }
        return nil
    }

    func parseDocument() throws -> DcYAMLNode {
        // Directives and document markers.
        if var first = nextMeaningful(from: 0) {
            var line = lines[first]
            var indent = try indentOf(line)
            var content = String(line.dropFirst(indent))
            if content.hasPrefix("%") {
                if content.hasPrefix("%TAG") { throw unsupported("tag directive") }
                // %YAML etc: skip directive lines.
                while content.hasPrefix("%") {
                    pos = first + 1
                    guard let nxt = nextMeaningful(from: pos) else {
                        throw fail("YAML input is empty.")
                    }
                    first = nxt
                    line = lines[first]
                    indent = try indentOf(line)
                    content = String(line.dropFirst(indent))
                }
            }
            if content == "---" || content.hasPrefix("--- ") {
                let rest = String(content.dropFirst(4))
                if rest.trimmingCharacters(in: .whitespaces).isEmpty {
                    pos = first + 1
                } else {
                    lines[first] = String(repeating: " ", count: indent) + rest
                    pos = first
                }
            } else {
                pos = first
            }
        }
        guard let start = nextMeaningful(from: pos) else {
            throw DcYAMLError(message: "YAML input is empty.")
        }
        pos = start
        let startIndent = try indentOf(lines[start])
        let node = try parseBlock(indent: startIndent)
        // Trailing content: allow `...`, reject a second document.
        if var trailing = nextMeaningful(from: pos) {
            var content = String(lines[trailing].dropFirst(try indentOf(lines[trailing])))
            if content == "..." {
                trailing += 1
                if nextMeaningful(from: trailing) != nil {
                    throw fail("unexpected content after document end")
                }
            } else if content == "---" || content.hasPrefix("--- ") {
                throw fail("Source contains multiple documents; please use YAML.parseAllDocuments()")
            } else {
                throw fail("unexpected content at line \(trailing + 1)")
            }
            _ = content
        }
        return node
    }

    func checkAnchorTag(_ value: String) throws {
        let v = value.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return }
        let firstWord = v.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        if firstWord.hasPrefix("&") && firstWord.count > 1 {
            throw unsupported("anchor \"\(firstWord)\"")
        }
        if firstWord.hasPrefix("!") {
            throw unsupported("tag \"\(firstWord)\"")
        }
        if firstWord.hasPrefix("*") && firstWord.count > 1 && !v.contains(" ") || (firstWord.hasPrefix("*") && v == firstWord) {
            throw unsupported("alias \"\(firstWord)\"")
        }
        if v.hasPrefix("*") {
            throw unsupported("alias")
        }
    }

    func parseBlock(indent: Int) throws -> DcYAMLNode {
        guard let idx = nextMeaningful(from: pos) else { return .scalar(.null) }
        pos = idx
        let lineIndent = try indentOf(lines[idx])
        guard lineIndent >= indent else { return .scalar(.null) }
        let content = String(lines[idx].dropFirst(lineIndent))
        if content == "-" || content.hasPrefix("- ") {
            return try parseSequence(indent: lineIndent)
        }
        if try findKeyColon(content) != nil || content.hasPrefix("? ") {
            return try parseMapping(indent: lineIndent)
        }
        if isBlockScalarHeader(content) {
            pos = idx + 1
            let scalar = try consumeBlockScalar(header: content, parentIndent: lineIndent - 1)
            return .scalar(.string(scalar))
        }
        // Plain/quoted/flow scalar block.
        let value = try consumeInlineValue(firstLineContent: content, baseIndent: lineIndent)
        pos += 1
        return try parseInlineValue(value, baseIndent: lineIndent)
    }

    func parseSequence(indent: Int) throws -> DcYAMLNode {
        var items: [DcYAMLNode] = []
        while let idx = nextMeaningful(from: pos) {
            let lineIndent = try indentOf(lines[idx])
            if lineIndent != indent { break }
            let content = String(lines[idx].dropFirst(lineIndent))
            guard content == "-" || content.hasPrefix("- ") else { break }
            let rest = content == "-" ? "" : String(content.dropFirst(2))
            if rest.trimmingCharacters(in: .whitespaces).isEmpty {
                pos = idx + 1
                if let nxt = nextMeaningful(from: pos), try indentOf(lines[nxt]) > indent {
                    pos = nxt
                    items.append(try parseBlock(indent: try indentOf(lines[nxt])))
                } else {
                    items.append(.scalar(.null))
                }
            } else {
                // Rewrite the line at its virtual indent and parse a block.
                let virtual = indent + 2
                lines[idx] = String(repeating: " ", count: virtual) + rest
                pos = idx
                items.append(try parseBlock(indent: virtual))
            }
        }
        return .seq(items)
    }

    /// Finds a mapping colon in block context: `:` at flow depth 0, outside
    /// quotes, followed by space or end of line. Returns index into content.
    func findKeyColon(_ content: String) throws -> String.Index? {
        let chars = Array(content)
        var depth = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "'" {
                i += 1
                while i < chars.count {
                    if chars[i] == "'" {
                        if i + 1 < chars.count && chars[i + 1] == "'" { i += 2; continue }
                        break
                    }
                    i += 1
                }
            } else if c == "\"" {
                i += 1
                while i < chars.count {
                    if chars[i] == "\\" { i += 2; continue }
                    if chars[i] == "\"" { break }
                    i += 1
                }
            } else if c == "[" || c == "{" {
                depth += 1
            } else if c == "]" || c == "}" {
                depth -= 1
            } else if c == ":" && depth == 0 {
                if i + 1 == chars.count || chars[i + 1] == " " || chars[i + 1] == "\t" {
                    return content.index(content.startIndex, offsetBy: i)
                }
            } else if c == "#" && i > 0 && chars[i - 1] == " " {
                return nil
            }
            i += 1
        }
        return nil
    }

    func parseKey(_ raw: String) throws -> String {
        let key = raw.trimmingCharacters(in: .whitespaces)
        if key == "<<" {
            throw unsupported("merge key \"<<\"")
        }
        if key.hasPrefix("?") {
            throw unsupported("complex key")
        }
        if key.hasPrefix("\"") || key.hasPrefix("'") {
            let scalar = try parseQuotedScalar(key)
            if case .string(let s) = scalar { return s }
            return String(describing: scalar)
        }
        try checkAnchorTag(key)
        return key
    }

    func parseMapping(indent: Int) throws -> DcYAMLNode {
        var pairs: [(String, DcYAMLNode)] = []
        while let idx = nextMeaningful(from: pos) {
            let lineIndent = try indentOf(lines[idx])
            if lineIndent != indent { break }
            let content = String(lines[idx].dropFirst(lineIndent))
            if content == "-" || content.hasPrefix("- ") { break }
            if content.hasPrefix("? ") { throw unsupported("complex key") }
            guard let colon = try findKeyColon(content) else { break }
            let keyRaw = String(content[..<colon])
            let key = try parseKey(keyRaw)
            var valuePart = String(content[content.index(after: colon)...])
            if valuePart.hasPrefix(" ") { valuePart.removeFirst() }
            // Block scalar?
            let valueTrimmed = valuePart.trimmingCharacters(in: .whitespaces)
            if isBlockScalarHeader(valueTrimmed) {
                pos = idx + 1
                let scalar = try consumeBlockScalar(header: valueTrimmed, parentIndent: indent)
                pairs.append((key, .scalar(.string(scalar))))
                continue
            }
            let withoutComment = stripPlainComment(valuePart)
            if withoutComment.trimmingCharacters(in: .whitespaces).isEmpty {
                pos = idx + 1
                if let nxt = nextMeaningful(from: pos) {
                    let nxtIndent = try indentOf(lines[nxt])
                    let nxtContent = String(lines[nxt].dropFirst(nxtIndent))
                    if nxtIndent > indent {
                        pos = nxt
                        pairs.append((key, try parseBlock(indent: nxtIndent)))
                        continue
                    }
                    if nxtIndent == indent && (nxtContent == "-" || nxtContent.hasPrefix("- ")) {
                        pos = nxt
                        pairs.append((key, try parseSequence(indent: indent)))
                        continue
                    }
                }
                pairs.append((key, .scalar(.null)))
                continue
            }
            try checkAnchorTag(valuePart)
            let combined = try consumeInlineValue(firstLineContent: valuePart, baseIndent: indent)
            pos = idx + 1
            let node = try parseInlineValue(combined, baseIndent: indent)
            pairs.append((key, node))
        }
        return .map(pairs)
    }

    func isBlockScalarHeader(_ s: String) -> Bool {
        var value = s
        // Strip trailing comment.
        value = stripPlainComment(value)
        let v = value.trimmingCharacters(in: .whitespaces)
        guard let f = v.first, f == "|" || f == ">" else { return false }
        let rest = v.dropFirst()
        return rest.allSatisfy { $0 == "+" || $0 == "-" || ($0 >= "0" && $0 <= "9") } && rest.count <= 2
    }

    func consumeBlockScalar(header: String, parentIndent: Int) throws -> String {
        let h = stripPlainComment(header).trimmingCharacters(in: .whitespaces)
        let style = h.first ?? "|"
        var chomping: Character? = nil
        var indentIndicator: Int? = nil
        for c in h.dropFirst() {
            if c == "+" || c == "-" { chomping = c }
            else if c >= "0" && c <= "9" { indentIndicator = Int(String(c)) }
        }
        // Collect lines: blank, or indented more than parent.
        var collected: [String] = []
        var blockIndent: Int? = indentIndicator.map { parentIndent + $0 }
        var i = pos
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                collected.append("")
                i += 1
                continue
            }
            let ind = try indentOf(line)
            if blockIndent == nil {
                if ind <= parentIndent { break }
                blockIndent = ind
            }
            guard let bi = blockIndent, ind >= bi else { break }
            collected.append(String(line.dropFirst(bi)))
            i += 1
        }
        pos = i
        // Trailing blank lines belong to chomping only when kept; count them.
        var trailingBlanks = 0
        while trailingBlanks < collected.count && collected[collected.count - 1 - trailingBlanks].isEmpty {
            trailingBlanks += 1
        }
        let core = Array(collected.dropLast(trailingBlanks))
        let body: String
        if style == "|" {
            body = core.joined(separator: "\n")
        } else {
            var folded = ""
            var prevBlank = true
            var first = true
            for line in core {
                if line.isEmpty {
                    folded += "\n"
                    prevBlank = true
                } else {
                    if !first && !prevBlank { folded += " " }
                    folded += line
                    prevBlank = false
                }
                first = false
            }
            body = folded
        }
        switch chomping {
        case "-":
            return body
        case "+":
            return body + String(repeating: "\n", count: trailingBlanks + (core.isEmpty ? 0 : 1))
        default:
            return body.isEmpty ? "" : body + "\n"
        }
    }

    func stripPlainComment(_ s: String) -> String {
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "'" {
                i += 1
                while i < chars.count && chars[i] != "'" { i += 1 }
            } else if c == "\"" {
                i += 1
                while i < chars.count {
                    if chars[i] == "\\" { i += 2; continue }
                    if chars[i] == "\"" { break }
                    i += 1
                }
            } else if c == "#" && (i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t") {
                return String(chars[0..<i])
            }
            i += 1
        }
        return s
    }

    /// Gathers continuation lines for an inline value starting on the current
    /// line (pos points at that line). Advances pos past consumed lines - 1.
    func consumeInlineValue(firstLineContent: String, baseIndent: Int) throws -> String {
        var combined = firstLineContent
        var idx = pos
        func flowDepth(_ s: String) -> Int {
            var depth = 0
            var inS = false, inD = false
            var prev: Character? = nil
            for c in s {
                if inS { if c == "'" { inS = false } }
                else if inD { if c == "\"" && prev != "\\" { inD = false } }
                else if c == "'" { inS = true }
                else if c == "\"" { inD = true }
                else if c == "[" || c == "{" { depth += 1 }
                else if c == "]" || c == "}" { depth -= 1 }
                prev = c
            }
            return depth
        }
        func quoteOpen(_ s: String) -> Bool {
            let t = s.trimmingCharacters(in: .whitespaces)
            guard let f = t.first else { return false }
            if f == "'" {
                var count = 0
                for c in t { if c == "'" { count += 1 } }
                return count % 2 == 1 && !(t.hasSuffix("'") && t.count > 1 && !t.hasSuffix("''"))
            }
            if f == "\"" {
                var escaped = false
                var open = false
                for c in t {
                    if escaped { escaped = false; continue }
                    if c == "\\" { escaped = true; continue }
                    if c == "\"" { open.toggle() }
                }
                return open
            }
            return false
        }
        while flowDepth(combined) > 0 || quoteOpen(combined) {
            guard idx + 1 < lines.count else { break }
            idx += 1
            combined += "\n" + lines[idx]
        }
        if flowDepth(combined) <= 0 && !quoteOpen(combined) {
            // Plain scalar continuation: following more-indented lines fold.
            let trimmedFirst = combined.trimmingCharacters(in: .whitespaces)
            let isFlowOrQuoted = trimmedFirst.hasPrefix("[") || trimmedFirst.hasPrefix("{")
                || trimmedFirst.hasPrefix("\"") || trimmedFirst.hasPrefix("'")
            if !isFlowOrQuoted {
                while idx + 1 < lines.count {
                    let nxt = lines[idx + 1]
                    if nxt.trimmingCharacters(in: .whitespaces).isEmpty { break }
                    let ind = try indentOf(nxt)
                    if ind <= baseIndent { break }
                    let content = String(nxt.dropFirst(ind))
                    if try findKeyColon(content) != nil { break }
                    idx += 1
                    combined += "\n" + String(nxt.dropFirst(ind))
                }
            }
        }
        pos = idx
        return combined
    }

    func parseInlineValue(_ raw: String, baseIndent: Int) throws -> DcYAMLNode {
        var s = raw
        // Block scalar as a whole block value (e.g. top-level or seq item).
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if isBlockScalarHeader(trimmed) {
            let scalar = try consumeBlockScalar(header: trimmed, parentIndent: baseIndent - 1)
            return .scalar(.string(scalar))
        }
        try checkAnchorTag(s)
        let value = stripPlainComment(s).trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return .scalar(.null) }
        if value.hasPrefix("[") || value.hasPrefix("{") {
            var parser = DcYAMLFlowParser(slug: slug, text: value)
            let node = try parser.parseValue()
            parser.skipSpaces()
            if parser.pos < parser.chars.count {
                // Trailing comment already stripped; anything else is junk.
                let rest = String(parser.chars[parser.pos...]).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty && !rest.hasPrefix("#") {
                    throw fail("unexpected trailing characters \"\(rest)\"")
                }
            }
            return node
        }
        if value.hasPrefix("\"") || value.hasPrefix("'") {
            return .scalar(try parseQuotedScalar(value))
        }
        // Folded plain scalar: newlines become single spaces.
        let folded = value.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
        return .scalar(dcYAMLPlainScalar(folded))
    }

    func parseQuotedScalar(_ value: String) throws -> DcYAMLScalar {
        let chars = Array(value)
        guard let first = chars.first else { return .null }
        if first == "'" {
            var out = ""
            var i = 1
            var closed = false
            while i < chars.count {
                let c = chars[i]
                if c == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                    closed = true
                    i += 1
                    break
                }
                if c == "\n" {
                    // Fold: newline + surrounding whitespace -> one space.
                    while out.last == " " { out.removeLast() }
                    out.append(" ")
                    i += 1
                    while i < chars.count && (chars[i] == " " || chars[i] == "\t") { i += 1 }
                    continue
                }
                out.append(c)
                i += 1
            }
            if !closed { throw fail("unterminated single-quoted string") }
            let rest = String(chars[i...]).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty && !rest.hasPrefix("#") {
                throw fail("unexpected characters after quoted string")
            }
            return .string(out)
        }
        // Double-quoted.
        var out = ""
        var i = 1
        var closed = false
        while i < chars.count {
            let c = chars[i]
            if c == "\"" { closed = true; i += 1; break }
            if c == "\\" {
                guard i + 1 < chars.count else { break }
                let e = chars[i + 1]
                switch e {
                case "0": out.append("\u{0}")
                case "a": out.append("\u{7}")
                case "b": out.append("\u{8}")
                case "t", "\t": out.append("\t")
                case "n": out.append("\n")
                case "v": out.append("\u{B}")
                case "f": out.append("\u{C}")
                case "r": out.append("\r")
                case "e": out.append("\u{1B}")
                case " ": out.append(" ")
                case "\"": out.append("\"")
                case "/": out.append("/")
                case "\\": out.append("\\")
                case "N": out.append("\u{85}")
                case "_": out.append("\u{A0}")
                case "L": out.append("\u{2028}")
                case "P": out.append("\u{2029}")
                case "\n":
                    i += 1
                    while i + 1 < chars.count && (chars[i + 1] == " " || chars[i + 1] == "\t") { i += 1 }
                case "x", "u", "U":
                    let n = e == "x" ? 2 : e == "u" ? 4 : 8
                    guard i + 1 + n < chars.count + 1, i + 2 + n <= chars.count else {
                        throw fail("invalid escape sequence")
                    }
                    let hex = String(chars[(i + 2)..<(i + 2 + n)])
                    guard let v = UInt32(hex, radix: 16), let scalar = UnicodeScalar(v) else {
                        throw fail("invalid escape sequence \\(e)\(hex)")
                    }
                    out.unicodeScalars.append(scalar)
                    i += n
                default:
                    throw fail("unknown escape character \"\(e)\"")
                }
                i += 2
                continue
            }
            if c == "\n" {
                while out.last == " " { out.removeLast() }
                out.append(" ")
                i += 1
                while i < chars.count && (chars[i] == " " || chars[i] == "\t") { i += 1 }
                continue
            }
            out.append(c)
            i += 1
        }
        if !closed { throw fail("unterminated double-quoted string") }
        let rest = String(chars[i...]).trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty && !rest.hasPrefix("#") {
            throw fail("unexpected characters after quoted string")
        }
        return .string(out)
    }
}

func dcYAMLPlainScalar(_ s: String) -> DcYAMLScalar {
    switch s {
    case "", "~", "null", "Null", "NULL": return .null
    case "true", "True", "TRUE": return .bool(true)
    case "false", "False", "FALSE": return .bool(false)
    default: break
    }
    let lower = s.lowercased()
    if lower == ".inf" || lower == "+.inf" { return .float(.infinity) }
    if lower == "-.inf" { return .float(-.infinity) }
    if lower == ".nan" { return .float(.nan) }
    // Integers: decimal (optional sign, leading zeros kept decimal), 0o, 0x.
    func decimalInt(_ t: String) -> String? {
        var body = t
        var sign = ""
        if body.hasPrefix("+") { body.removeFirst() }
        else if body.hasPrefix("-") { sign = "-"; body.removeFirst() }
        let digits = body.replacingOccurrences(of: "_", with: "")
        guard !digits.isEmpty, digits.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        let stripped = digits.drop(while: { $0 == "0" })
        let norm = stripped.isEmpty ? "0" : String(stripped)
        if norm == "0" { return "0" }
        return sign + norm
    }
    if s.hasPrefix("0x") || s.hasPrefix("0X") {
        let hex = String(s.dropFirst(2))
        if !hex.isEmpty && hex.allSatisfy({ $0.isHexDigit }),
           let v = UInt64(hex, radix: 16) {
            return .int(String(v))
        }
        return .string(s)
    }
    if s.hasPrefix("0o") || s.hasPrefix("0O") {
        let oct = String(s.dropFirst(2))
        if !oct.isEmpty && oct.allSatisfy({ $0 >= "0" && $0 <= "7" }),
           let v = UInt64(oct, radix: 8) {
            return .int(String(v))
        }
        return .string(s)
    }
    if let dec = decimalInt(s) { return .int(dec) }
    // Floats: digits with dot/exponent.
    let cleaned = s.replacingOccurrences(of: "_", with: "")
    if let d = Double(cleaned) {
        let body = cleaned
        let hasDot = body.contains(".")
        let hasExp = body.contains("e") || body.contains("E")
        let mantissa = body.split(separator: "e").first.map(String.init)
            ?? body.split(separator: "E").first.map(String.init) ?? body
        let mantissaDigits = mantissa.filter { $0 >= "0" && $0 <= "9" }
        if (hasDot || hasExp) && mantissaDigits.count > 0
            && mantissa.allSatisfy({ ($0 >= "0" && $0 <= "9") || $0 == "." || $0 == "+" || $0 == "-" }) {
            return .float(d)
        }
    }
    return .string(s)
}

// MARK: - Flow parser

struct DcYAMLFlowParser {
    let slug: String
    var chars: [Character]
    var pos = 0

    init(slug: String, text: String) {
        self.slug = slug
        self.chars = Array(text)
    }

    var err: DcYAMLError { DcYAMLError(message: "invalid flow collection") }

    mutating func skipSpaces() {
        while pos < chars.count && (chars[pos] == " " || chars[pos] == "\t" || chars[pos] == "\n" || chars[pos] == "\r") {
            pos += 1
        }
        if pos < chars.count && chars[pos] == "#" {
            while pos < chars.count && chars[pos] != "\n" { pos += 1 }
            skipSpaces()
        }
    }

    mutating func parseValue() throws -> DcYAMLNode {
        skipSpaces()
        guard pos < chars.count else { return .scalar(.null) }
        let c = chars[pos]
        if c == "[" {
            pos += 1
            var items: [DcYAMLNode] = []
            while true {
                skipSpaces()
                guard pos < chars.count else { throw err }
                if chars[pos] == "]" { pos += 1; break }
                items.append(try parseValue())
                skipSpaces()
                guard pos < chars.count else { throw err }
                if chars[pos] == "," { pos += 1; continue }
                if chars[pos] == "]" { pos += 1; break }
                throw err
            }
            return .seq(items)
        }
        if c == "{" {
            pos += 1
            var pairs: [(String, DcYAMLNode)] = []
            while true {
                skipSpaces()
                guard pos < chars.count else { throw err }
                if chars[pos] == "}" { pos += 1; break }
                let keyNode = try parseValue()
                let key: String
                switch keyNode {
                case .scalar(.string(let s)): key = s
                case .scalar(.int(let s)): key = s
                case .scalar(.bool(let b)): key = b ? "true" : "false"
                case .scalar(.null): key = "null"
                case .scalar(.float(let f)): key = dcYAMLFloatString(f)
                default: throw err
                }
                skipSpaces()
                var value: DcYAMLNode = .scalar(.null)
                if pos < chars.count && chars[pos] == ":" {
                    pos += 1
                    value = try parseValue()
                }
                pairs.append((key, value))
                skipSpaces()
                guard pos < chars.count else { throw err }
                if chars[pos] == "," { pos += 1; continue }
                if chars[pos] == "}" { pos += 1; break }
                throw err
            }
            return .map(pairs)
        }
        if c == "\"" || c == "'" {
            let start = pos
            pos += 1
            if c == "'" {
                while pos < chars.count {
                    if chars[pos] == "'" {
                        if pos + 1 < chars.count && chars[pos + 1] == "'" { pos += 2; continue }
                        pos += 1; break
                    }
                    pos += 1
                }
            } else {
                while pos < chars.count {
                    if chars[pos] == "\\" { pos += 2; continue }
                    if chars[pos] == "\"" { pos += 1; break }
                    pos += 1
                }
            }
            let raw = String(chars[start..<pos])
            let delegate = DcYAMLParser(slug: slug, text: raw)
            return .scalar(try delegate.parseQuotedScalar(raw))
        }
        if c == "&" || c == "!" || c == "*" {
            throw EngineError.unsupported(
                slug: slug,
                reason: "YAML anchors, aliases, and tags are not supported by the native formatter (found \"\(c)\").")
        }
        // Plain scalar until ,]} or : followed by space/,/}/].
        var s = ""
        while pos < chars.count {
            let ch = chars[pos]
            if ch == "," || ch == "]" || ch == "}" || ch == "\n" { break }
            if ch == ":" {
                let next: Character? = pos + 1 < chars.count ? chars[pos + 1] : nil
                if next == nil || next == " " || next == "," || next == "}" || next == "]" || next == "\t" {
                    break
                }
            }
            if ch == "#" && (s.last == " " || s.isEmpty) { break }
            s.append(ch)
            pos += 1
        }
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        if trimmed == "<<" {
            throw EngineError.unsupported(
                slug: slug,
                reason: "YAML anchors, aliases, and tags are not supported by the native formatter (found merge key \"<<\").")
        }
        return .scalar(dcYAMLPlainScalar(trimmed))
    }
}

// MARK: - YAML emitter

func dcYAMLFloatString(_ v: Double) -> String {
    if v.isNaN { return ".nan" }
    if v.isInfinite { return v > 0 ? ".inf" : "-.inf" }
    return dcJSNum(v)
}

func dcYAMLStringNeedsQuotes(_ s: String) -> Bool {
    if s.isEmpty { return true }
    if s != s.trimmingCharacters(in: .whitespaces) { return true }
    if case .string = dcYAMLPlainScalar(s) {} else { return true }
    if s.contains(": ") || s.hasSuffix(":") || s.contains(" #") { return true }
    if s.contains("\"") || s.contains("\\") { return true }
    for scalar in s.unicodeScalars {
        if scalar.value < 0x20 || scalar.value == 0x7F { return true }
    }
    let first = s.first!
    if "!&*[]{},#|>@`\"'%".contains(first) { return true }
    if (first == "-" || first == "?" || first == ":")
        && (s.count == 1 || s.dropFirst().first == " ") { return true }
    if first == "-" && s.contains(" ") && s.hasPrefix("- ") { return true }
    return false
}

func dcYAMLEmitScalar(_ s: DcYAMLScalar) -> String {
    switch s {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .int(let v): return v
    case .float(let f): return dcYAMLFloatString(f)
    case .string(let str):
        return dcYAMLStringNeedsQuotes(str) ? dcJSONString(str) : str
    }
}

func dcYAMLEmitKey(_ key: String) -> String {
    if key.contains("\n") || dcYAMLStringNeedsQuotes(key) { return dcJSONString(key) }
    return key
}

func dcYAMLBlockLines(_ str: String) -> (header: String, body: [String]) {
    var trailing = 0
    for c in str.reversed() {
        if c == "\n" { trailing += 1 } else { break }
    }
    let header: String
    if trailing == 0 { header = "|-" }
    else if trailing == 1 { header = "|" }
    else { header = "|+" }
    var body = str.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    if trailing > 0 { body = Array(body.dropLast(trailing)) }
    if trailing > 1 {
        body += Array(repeating: "", count: trailing - 1)
    }
    return (header, body)
}

func dcYAMLEmit(_ node: DcYAMLNode, indent: Int, level: Int) -> [String] {
    let pad = String(repeating: " ", count: indent * level)
    switch node {
    case .scalar(let s):
        if case .string(let str) = s, str.contains("\n") {
            let (header, body) = dcYAMLBlockLines(str)
            let contentPad = String(repeating: " ", count: indent * (level + 1))
            return [pad + header] + body.map { $0.isEmpty ? "" : contentPad + $0 }
        }
        return [pad + dcYAMLEmitScalar(s)]
    case .seq(let items):
        if items.isEmpty { return [pad + "[]"] }
        var out: [String] = []
        let itemPad = String(repeating: " ", count: indent * level)
        for item in items {
            switch item {
            case .scalar(let s):
                if case .string(let str) = s, str.contains("\n") {
                    let (header, body) = dcYAMLBlockLines(str)
                    let contentPad = String(repeating: " ", count: indent * (level + 1))
                    out.append(itemPad + "- " + header)
                    out += body.map { $0.isEmpty ? "" : contentPad + $0 }
                } else {
                    out.append(itemPad + "- " + dcYAMLEmitScalar(s))
                }
            case .seq, .map:
                let sub = dcYAMLEmit(item, indent: indent, level: level + 1)
                if sub.isEmpty { out.append(itemPad + "- []"); continue }
                let first = sub[0]
                let stripped = String(first.dropFirst(indent * (level + 1)))
                out.append(itemPad + "- " + stripped)
                out.append(contentsOf: sub.dropFirst())
            }
        }
        return out
    case .map(let pairs):
        if pairs.isEmpty { return [pad + "{}"] }
        var out: [String] = []
        for (key, value) in pairs {
            let keyStr = dcYAMLEmitKey(key)
            switch value {
            case .scalar(let s):
                if case .string(let str) = s, str.contains("\n") {
                    let (header, body) = dcYAMLBlockLines(str)
                    let contentPad = String(repeating: " ", count: indent * (level + 1))
                    out.append(pad + keyStr + ": " + header)
                    out += body.map { $0.isEmpty ? "" : contentPad + $0 }
                } else {
                    out.append(pad + keyStr + ": " + dcYAMLEmitScalar(s))
                }
            case .seq(let items) where items.isEmpty:
                out.append(pad + keyStr + ": []")
            case .map(let sub) where sub.isEmpty:
                out.append(pad + keyStr + ": {}")
            case .seq, .map:
                out.append(pad + keyStr + ":")
                out.append(contentsOf: dcYAMLEmit(value, indent: indent, level: level + 1))
            }
        }
        return out
    }
}

func dcYAMLToJSON(_ node: DcYAMLNode, indent: Int, level: Int) -> String {
    let pad = String(repeating: " ", count: indent * level)
    let padIn = String(repeating: " ", count: indent * (level + 1))
    switch node {
    case .scalar(let s):
        switch s {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let v): return v
        case .float(let f): return (f.isNaN || f.isInfinite) ? "null" : dcJSNum(f)
        case .string(let str): return dcJSONString(str)
        }
    case .seq(let items):
        if items.isEmpty { return "[]" }
        if indent == 0 {
            return "[" + items.map { dcYAMLToJSON($0, indent: 0, level: 0) }.joined(separator: ",") + "]"
        }
        return "[\n" + items.map { padIn + dcYAMLToJSON($0, indent: indent, level: level + 1) }
            .joined(separator: ",\n") + "\n" + pad + "]"
    case .map(let pairs):
        if pairs.isEmpty { return "{}" }
        if indent == 0 {
            return "{" + pairs.map { "\(dcJSONString($0.0)):\(dcYAMLToJSON($0.1, indent: 0, level: 0))" }
                .joined(separator: ",") + "}"
        }
        return "{\n" + pairs.map {
            padIn + dcJSONString($0.0) + ": " + dcYAMLToJSON($0.1, indent: indent, level: level + 1)
        }.joined(separator: ",\n") + "\n" + pad + "}"
    }
}

func dcYAML(_ input: ToolInput) async throws -> ToolOutput {
    let text = try dcRequiredText(input)
    let indent = Swift.max(1, Int(dcRound(dcOptNum(input, "indent", 2))))
    let parser = DcYAMLParser(slug: input.slug, text: text)
    let node: DcYAMLNode
    do {
        node = try parser.parseDocument()
    } catch let e as EngineError {
        if case .unsupported = e { throw e }
        throw dcInvalid(input.slug, "Invalid YAML: \(e.errorDescription ?? "")")
    } catch let e as DcYAMLError {
        throw dcInvalid(input.slug, "Invalid YAML: \(e.message)")
    }
    let formatted: String
    if dcOptStr(input, "as", "yaml") == "json" {
        formatted = dcYAMLToJSON(node, indent: indent, level: 0)
    } else {
        formatted = dcYAMLEmit(node, indent: indent, level: 0).joined(separator: "\n") + "\n"
    }
    return dcTextOutput(formatted, kind: .code)
}
