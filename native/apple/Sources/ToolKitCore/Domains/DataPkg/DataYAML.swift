import Foundation

// Subset YAML parser/emitter matching the `yaml` npm package defaults for
// block mappings/sequences, flow collections, quoted/plain scalars and
// literal/folded block scalars. Anchors/aliases are supported for scalar
// and inline values. Timestamps stay strings (yaml package default).

func dpSlugError(_ slug: String, _ message: String) -> EngineError {
    .invalidInput(slug: slug, message: message)
}

func dpYAMLResolvePlain(_ t: String) -> DPValue {
    switch t {
    case "~", "null", "Null", "NULL", "": return .null
    case "true", "True", "TRUE": return .bool(true)
    case "false", "False", "FALSE": return .bool(false)
    default: break
    }
    let lower = t.lowercased()
    if lower == ".inf" || lower == "+.inf" { return .number(.infinity) }
    if lower == "-.inf" { return .number(-Double.infinity) }
    if lower == ".nan" { return .number(.nan) }
    // int forms
    if let v = dpYAMLInt(t) { return .number(Double(v)) }
    if dpYAMLIsFloat(t) {
        return .number(Double(t) ?? 0)
    }
    return .string(t)
}

func dpYAMLInt(_ t: String) -> Int64? {
    var s = t
    var neg = false
    if s.hasPrefix("-") { neg = true; s = String(s.dropFirst()) }
    else if s.hasPrefix("+") { s = String(s.dropFirst()) }
    if s.hasPrefix("0x") || s.hasPrefix("0X") {
        guard let v = Int64(s.dropFirst(2), radix: 16) else { return nil }
        return neg ? -v : v
    }
    if s.hasPrefix("0o") || s.hasPrefix("0O") {
        guard let v = Int64(s.dropFirst(2), radix: 8) else { return nil }
        return neg ? -v : v
    }
    guard !s.isEmpty, s.allSatisfy({ $0.isNumber }) else { return nil }
    if s.count > 1 && s.hasPrefix("0") { return nil } // leading zero stays string in core schema
    guard let v = Int64(s) else { return nil }
    return neg ? -v : v
}

func dpYAMLIsFloat(_ t: String) -> Bool {
    var s = t
    if s.hasPrefix("-") || s.hasPrefix("+") { s = String(s.dropFirst()) }
    guard !s.isEmpty else { return false }
    var sawDigit = false, sawDot = false, sawExp = false
    var i = s.startIndex
    while i < s.endIndex {
        let c = s[i]
        if c.isNumber { sawDigit = true }
        else if c == "." && !sawDot && !sawExp { sawDot = true }
        else if (c == "e" || c == "E") && sawDigit && !sawExp {
            sawExp = true
            let n = s.index(after: i)
            if n < s.endIndex && (s[n] == "+" || s[n] == "-") { i = n }
        } else { return false }
        i = s.index(after: i)
    }
    return sawDigit && (sawDot || sawExp)
}

func dpYAMLNeedsQuote(_ s: String) -> Bool {
    if s.isEmpty { return true }
    if s.first!.isWhitespace || s.last!.isWhitespace { return true }
    if s.contains("\n") || s.contains("\r") || s.contains("\"") || s.contains("\\") { return true }
    for sc in s.unicodeScalars where sc.value < 0x20 { return true }
    if s.contains(": ") || s.hasSuffix(":") || s.contains(" #") { return true }
    let first = s.first!
    if "!&*[]{},#|>@`%".contains(first) { return true }
    if first == "-" || first == "?" || first == ":" {
        if s.count == 1 || s.dropFirst().first!.isWhitespace { return true }
    }
    if first == "'" { return true }
    switch dpYAMLResolvePlain(s) {
    case .string: return false
    default: return true
    }
}

func dpYAMLScalarRepr(_ v: DPValue) -> String {
    switch v {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let d): return d.isFinite ? dpJSNumberString(d) : (d.isNaN ? ".nan" : (d > 0 ? ".inf" : "-.inf"))
    case .string(let s): return dpYAMLNeedsQuote(s) ? dpJSONString(s) : s
    case .array(let a): return a.isEmpty ? "[]" : ""
    case .object(let p): return p.isEmpty ? "{}" : ""
    }
}

func dpYAMLEmitLines(_ v: DPValue, indent: Int) -> [String] {
    let pad = String(repeating: " ", count: indent)
    switch v {
    case .object(let p):
        if p.isEmpty { return [pad + "{}"] }
        var lines: [String] = []
        for (k, val) in p {
            let key = dpYAMLNeedsQuote(k) ? dpJSONString(k) : k
            switch val {
            case .object(let cp) where !cp.isEmpty:
                lines.append(pad + key + ":")
                lines.append(contentsOf: dpYAMLEmitLines(val, indent: indent + 2))
            case .array(let ca) where !ca.isEmpty:
                lines.append(pad + key + ":")
                lines.append(contentsOf: dpYAMLEmitLines(val, indent: indent + 2))
            default:
                lines.append(pad + key + ": " + dpYAMLScalarRepr(val))
            }
        }
        return lines
    case .array(let a):
        if a.isEmpty { return [pad + "[]"] }
        var lines: [String] = []
        for item in a {
            let isNonEmptyContainer: Bool
            switch item {
            case .object(let cp): isNonEmptyContainer = !cp.isEmpty
            case .array(let ca): isNonEmptyContainer = !ca.isEmpty
            default: isNonEmptyContainer = false
            }
            if isNonEmptyContainer {
                let sub = dpYAMLEmitLines(item, indent: indent + 2)
                for (idx, line) in sub.enumerated() {
                    if idx == 0 {
                        lines.append(pad + "- " + String(line.dropFirst(indent + 2)))
                    } else {
                        lines.append(line)
                    }
                }
            } else {
                lines.append(pad + "- " + dpYAMLScalarRepr(item))
            }
        }
        return lines
    default:
        return [pad + dpYAMLScalarRepr(v)]
    }
}

func dpYAMLStringify(_ v: DPValue) -> String {
    dpYAMLEmitLines(v, indent: 0).joined(separator: "\n") + "\n"
}

// MARK: - YAML parser

struct DPYAMLLine {
    var raw: String
    var indent: Int
    var content: String // comment-stripped, right-trimmed
    var number: Int
}

func dpStripYAMLComment(_ s: String) -> String {
    var inSingle = false, inDouble = false
    var prev: Character = " "
    let chars = Array(s)
    for (i, c) in chars.enumerated() {
        if inDouble {
            if c == "\"" && prev != "\\" { inDouble = false }
        } else if inSingle {
            if c == "'" {
                if i + 1 < chars.count && chars[i + 1] == "'" { continue }
                inSingle = false
            }
        } else if c == "\"" { inDouble = true }
        else if c == "'" { inSingle = true }
        else if c == "#" && (i == 0 || prev == " " || prev == "\t") {
            return String(chars[..<i]).trimmingCharacters(in: .whitespaces)
        }
        prev = c
    }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

func dpMakeYAMLLines(_ text: String) -> [DPYAMLLine] {
    var lines: [DPYAMLLine] = []
    let rawLines = text.components(separatedBy: "\n")
    for (idx, rawWithCR) in rawLines.enumerated() {
        let raw = rawWithCR.hasSuffix("\r") ? String(rawWithCR.dropLast()) : rawWithCR
        var indent = 0
        for c in raw {
            if c == " " { indent += 1 } else if c == "\t" { indent += 1 } else { break }
        }
        let stripped = dpStripYAMLComment(raw)
        lines.append(DPYAMLLine(raw: raw, indent: indent, content: stripped, number: idx + 1))
    }
    return lines
}

// Find a mapping colon in a line: ':' at flow depth 0 followed by space/EOL,
// outside quotes. Returns index into content.
func dpYAMLMappingColon(_ s: String) -> String.Index? {
    var inSingle = false, inDouble = false
    var depth = 0
    var i = s.startIndex
    while i < s.endIndex {
        let c = s[i]
        if inDouble {
            if c == "\"" { inDouble = false }
        } else if inSingle {
            if c == "'" { inSingle = false }
        } else if c == "\"" { inDouble = true }
        else if c == "'" { inSingle = true }
        else if c == "[" || c == "{" { depth += 1 }
        else if c == "]" || c == "}" { depth -= 1 }
        else if c == ":" && depth == 0 {
            let n = s.index(after: i)
            if n == s.endIndex || s[n] == " " || s[n] == "\t" { return i }
        }
        i = s.index(after: i)
    }
    return nil
}

final class DPYAMLParser {
    var lines: [DPYAMLLine]
    var pos = 0
    var anchors: [String: DPValue] = [:]
    let slug: String

    init(text: String, slug: String) {
        self.lines = dpMakeYAMLLines(text)
        self.slug = slug
    }

    func err(_ message: String, line: Int) -> EngineError {
        .invalidInput(slug: slug, message: "Invalid YAML at line \(line): \(message)")
    }

    func skipBlank() {
        while pos < lines.count {
            let l = lines[pos]
            if l.content.isEmpty || l.content == "---" || l.content == "..." {
                // document markers: "---" at doc start is skipped; "..." ends doc
                if l.content == "..." { pos = lines.count; break }
                pos += 1
            } else { break }
        }
    }

    func peek() -> DPYAMLLine? {
        var p = pos
        while p < lines.count {
            let l = lines[p]
            if l.content.isEmpty || l.content == "---" { p += 1; continue }
            return l
        }
        return nil
    }

    func parseDocument() throws -> DPValue {
        skipBlank()
        guard pos < lines.count else { return .null }
        let v = try parseNode(minIndent: lines[pos].indent)
        skipBlank()
        return v
    }

    func parseNode(minIndent: Int) throws -> DPValue {
        skipBlank()
        guard pos < lines.count else { return .null }
        let line = lines[pos]
        if line.content == "-" || line.content.hasPrefix("- ") {
            return try parseSequence(indent: line.indent)
        }
        if dpYAMLMappingColon(line.content) != nil {
            return try parseMapping(indent: line.indent)
        }
        // scalar / flow on its own line
        pos += 1
        return try parseInlineValue(line.content, line: line.number)
    }

    func parseMapping(indent: Int) throws -> DPValue {
        var obj = DPValue.object([])
        while true {
            skipBlank()
            guard pos < lines.count else { break }
            let line = lines[pos]
            if line.indent != indent { break }
            if line.content == "-" || line.content.hasPrefix("- ") { break }
            guard let colon = dpYAMLMappingColon(line.content) else { break }
            let keyText = String(line.content[..<colon]).trimmingCharacters(in: .whitespaces)
            let rest = String(line.content[line.content.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            pos += 1
            let key = try parseKey(keyText, line: line.number)
            // anchor/tag only, with nested block following
            if let (anchor, remainder) = dpSplitAnchorTag(rest), remainder.isEmpty {
                let val = try parseNestedValue(parentIndent: indent, line: line.number)
                if let a = anchor { anchors[a] = val }
                obj.set(key, val)
                continue
            }
            let val: DPValue
            if rest.isEmpty {
                val = try parseNestedValue(parentIndent: indent, line: line.number)
            } else if rest.hasPrefix("|") || rest.hasPrefix(">") {
                val = .string(try parseBlockScalar(header: rest, parentIndent: indent, line: line.number))
                if let (anchorOpt, _) = dpSplitAnchorTag(rest), let anchor = anchorOpt { anchors[anchor] = val }
            } else {
                val = try parseInlineValue(rest, line: line.number)
            }
            obj.set(key, val)
        }
        return obj
    }

    func parseNestedValue(parentIndent: Int, line: Int) throws -> DPValue {
        if let next = peek() {
            if next.indent > parentIndent {
                return try parseNode(minIndent: next.indent)
            }
            if next.indent == parentIndent && (next.content == "-" || next.content.hasPrefix("- ")) {
                return try parseSequence(indent: next.indent)
            }
        }
        return .null
    }

    func parseSequence(indent: Int) throws -> DPValue {
        var arr: [DPValue] = []
        while true {
            skipBlank()
            guard pos < lines.count else { break }
            let line = lines[pos]
            if line.indent != indent { break }
            if !(line.content == "-" || line.content.hasPrefix("- ")) { break }
            let afterDash: String
            if line.content == "-" {
                afterDash = ""
            } else {
                afterDash = String(line.content.dropFirst(2))
            }
            let dashWidth = line.content.count - afterDash.count // includes trailing spaces simplicity: 2
            _ = dashWidth
            if afterDash.isEmpty {
                pos += 1
                if let next = peek(), next.indent > indent {
                    arr.append(try parseNode(minIndent: next.indent))
                } else {
                    arr.append(.null)
                }
                continue
            }
            // Rewrite current line as if content starts at indent+2.
            let virtualIndent = indent + 2
            lines[pos] = DPYAMLLine(raw: "", indent: virtualIndent, content: afterDash, number: line.number)
            if dpYAMLMappingColon(afterDash) != nil {
                arr.append(try parseMapping(indent: virtualIndent))
            } else if afterDash == "-" || afterDash.hasPrefix("- ") {
                arr.append(try parseSequence(indent: virtualIndent))
            } else {
                pos += 1
                arr.append(try parseInlineValue(afterDash, line: line.number))
            }
        }
        return .array(arr)
    }

    func parseBlockScalar(header: String, parentIndent: Int, line: Int) throws -> String {
        let folded = header.hasPrefix(">")
        let chomping: Character? = header.contains("-") ? "-" : (header.contains("+") ? "+" : nil)
        var collected: [String] = []
        var blockIndent: Int? = nil
        while pos < lines.count {
            let l = lines[pos]
            if l.raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                collected.append("")
                pos += 1
                continue
            }
            if l.indent <= parentIndent { break }
            if blockIndent == nil { blockIndent = l.indent }
            let bi = blockIndent!
            if l.indent < bi { break }
            let text = l.raw.count >= bi ? String(l.raw.dropFirst(bi)) : l.raw.trimmingCharacters(in: .whitespaces)
            collected.append(text)
            pos += 1
        }
        // drop trailing blank lines from collection walk-back for clip/strip math
        var trailingBlanks = 0
        while let last = collected.last, last.isEmpty {
            collected.removeLast()
            trailingBlanks += 1
        }
        let body: String
        if folded {
            var out = ""
            for (idx, l) in collected.enumerated() {
                if l.isEmpty {
                    out += "\n"
                } else {
                    if idx == 0 || collected[idx - 1].isEmpty {
                        out += l
                    } else {
                        out += " " + l
                    }
                }
            }
            body = out
        } else {
            body = collected.joined(separator: "\n")
        }
        if collected.isEmpty { return chomping == "+" ? String(repeating: "\n", count: trailingBlanks) : "" }
        switch chomping {
        case "-": return body
        case "+": return body + "\n" + String(repeating: "\n", count: trailingBlanks)
        default: return body + "\n"
        }
    }

    func parseKey(_ text: String, line: Int) throws -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("\"") || t.hasPrefix("'") {
            let v = try parseInlineValue(t, line: line)
            if case .string(let s) = v { return s }
            return t
        }
        if t.hasPrefix("[") || t.hasPrefix("{") {
            throw err("Complex mapping keys are not supported.", line: line)
        }
        return t
    }

    // Split leading &anchor / !!tag tokens. Returns (anchor, remainder).
    func dpSplitAnchorTag(_ text: String) -> (String?, String)? {
        var rest = text.trimmingCharacters(in: .whitespaces)
        var anchor: String? = nil
        var saw = false
        while rest.hasPrefix("&") || rest.hasPrefix("!") {
            let isAnchor = rest.hasPrefix("&")
            let token = rest.split(separator: " ", maxSplits: 1).first.map(String.init) ?? rest
            if isAnchor { anchor = String(token.dropFirst()) }
            saw = true
            rest = String(rest.dropFirst(token.count)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { break }
        }
        return saw ? (anchor, rest) : nil
    }

    func parseInlineValue(_ text: String, line: Int) throws -> DPValue {
        var t = text.trimmingCharacters(in: .whitespaces)
        var anchor: String? = nil
        var forceString = false
        // leading anchor/tag tokens
        while t.hasPrefix("&") || t.hasPrefix("!") {
            let token = t.split(separator: " ", maxSplits: 1).first.map(String.init) ?? t
            if token.hasPrefix("&") { anchor = String(token.dropFirst()) }
            if token == "!!str" { forceString = true }
            t = String(t.dropFirst(token.count)).trimmingCharacters(in: .whitespaces)
            if t.isEmpty { break }
        }
        if t.isEmpty {
            let v = DPValue.null
            if let a = anchor { anchors[a] = v }
            return v
        }
        if t.hasPrefix("*") {
            let name = String(t.dropFirst()).split(separator: " ").first.map(String.init) ?? ""
            guard let v = anchors[name] else { throw err("Unknown alias '\(name)'.", line: line) }
            return v
        }
        let v: DPValue
        if t.hasPrefix("[") || t.hasPrefix("{") {
            var parser = DPFlowParser(text: t, anchors: &anchors, line: line, slug: slug)
            v = try parser.parseValue()
            anchors = parser.anchors
            parser.skipWS()
            if !parser.atEnd {
                throw err("Unexpected trailing characters in flow value.", line: line)
            }
            if forceString { throw err("!!str tag on a collection is not supported.", line: line) }
        } else if t.hasPrefix("\"") {
            v = .string(try dpParseDoubleQuoted(t, line: line, slug: slug))
        } else if t.hasPrefix("'") {
            v = .string(try dpParseSingleQuoted(t, line: line, slug: slug))
        } else if forceString {
            v = .string(t)
        } else {
            v = dpYAMLResolvePlain(t)
        }
        if let a = anchor { anchors[a] = v }
        return v
    }
}

func dpParseSingleQuoted(_ t: String, line: Int, slug: String) throws -> String {
    var out = ""
    var i = t.index(after: t.startIndex)
    while i < t.endIndex {
        let c = t[i]
        if c == "'" {
            let n = t.index(after: i)
            if n < t.endIndex && t[n] == "'" { out.append("'"); i = t.index(after: n); continue }
            return out
        }
        out.append(c)
        i = t.index(after: i)
    }
    throw EngineError.invalidInput(slug: slug, message: "Invalid YAML at line \(line): Unterminated single-quoted string.")
}

func dpParseDoubleQuoted(_ t: String, line: Int, slug: String) throws -> String {
    var out = ""
    var i = t.index(after: t.startIndex)
    func bad(_ m: String) -> EngineError {
        .invalidInput(slug: slug, message: "Invalid YAML at line \(line): \(m)")
    }
    while i < t.endIndex {
        let c = t[i]
        if c == "\"" { return out }
        if c == "\\" {
            let n = t.index(after: i)
            guard n < t.endIndex else { throw bad("Unterminated escape sequence.") }
            let e = t[n]
            switch e {
            case "0": out.append("\u{0}")
            case "a": out.append("\u{07}")
            case "b": out.append("\u{08}")
            case "t", "\t": out.append("\t")
            case "n": out.append("\n")
            case "v": out.append("\u{0B}")
            case "f": out.append("\u{0C}")
            case "r": out.append("\r")
            case "e": out.append("\u{1B}")
            case "\"": out.append("\"")
            case "\\": out.append("\\")
            case "/": out.append("/")
            case " ": out.append(" ")
            case "N": out.append("\u{85}")
            case "_": out.append("\u{A0}")
            case "L": out.append("\u{2028}")
            case "P": out.append("\u{2029}")
            case "x":
                let hex = String(t[t.index(after: n)...].prefix(2))
                guard hex.count == 2, let v = UInt32(hex, radix: 16), let sc = UnicodeScalar(v) else { throw bad("Invalid \\x escape.") }
                out.unicodeScalars.append(sc)
                i = t.index(after: n); i = t.index(i, offsetBy: 2)
                continue
            case "u":
                let hex = String(t[t.index(after: n)...].prefix(4))
                guard hex.count == 4, let v = UInt32(hex, radix: 16), let sc = UnicodeScalar(v) else { throw bad("Invalid \\u escape.") }
                out.unicodeScalars.append(sc)
                i = t.index(after: n); i = t.index(i, offsetBy: 4)
                continue
            case "U":
                let hex = String(t[t.index(after: n)...].prefix(8))
                guard hex.count == 8, let v = UInt32(hex, radix: 16), let sc = UnicodeScalar(v) else { throw bad("Invalid \\U escape.") }
                out.unicodeScalars.append(sc)
                i = t.index(after: n); i = t.index(i, offsetBy: 8)
                continue
            default:
                throw bad("Unknown escape character '\(e)'.")
            }
            i = t.index(after: n)
            continue
        }
        out.append(c)
        i = t.index(after: i)
    }
    throw bad("Unterminated double-quoted string.")
}

struct DPFlowParser {
    var chars: [Character]
    var index = 0
    var anchors: [String: DPValue]
    var line: Int
    var slug: String

    init(text: String, anchors: inout [String: DPValue], line: Int, slug: String) {
        chars = Array(text)
        self.anchors = anchors
        self.line = line
        self.slug = slug
    }

    var atEnd: Bool { index >= chars.count }

    mutating func skipWS() {
        while index < chars.count && (chars[index] == " " || chars[index] == "\t") { index += 1 }
    }

    func err(_ m: String) -> EngineError {
        .invalidInput(slug: slug, message: "Invalid YAML at line \(line): \(m)")
    }

    mutating func parseValue() throws -> DPValue {
        skipWS()
        var anchor: String? = nil
        // anchor/tag prefix in flow
        if index < chars.count && (chars[index] == "&" || chars[index] == "!") {
            let start = index
            while index < chars.count && chars[index] != " " && chars[index] != "," && chars[index] != "]" && chars[index] != "}" { index += 1 }
            let token = String(chars[start..<index])
            if token.hasPrefix("&") { anchor = String(token.dropFirst()) }
            skipWS()
            if index >= chars.count { return .null }
        }
        guard index < chars.count else { return .null }
        let c = chars[index]
        let v: DPValue
        if c == "[" {
            index += 1
            var arr: [DPValue] = []
            skipWS()
            if index < chars.count && chars[index] == "]" { index += 1; v = .array(arr) }
            else {
                while true {
                    arr.append(try parseValue())
                    skipWS()
                    if index < chars.count && chars[index] == "]" { index += 1; break }
                    guard index < chars.count && chars[index] == "," else { throw err("Expected ',' or ']' in flow sequence.") }
                    index += 1
                }
                v = .array(arr)
            }
        } else if c == "{" {
            index += 1
            var obj = DPValue.object([])
            skipWS()
            if index < chars.count && chars[index] == "}" { index += 1; v = obj }
            else {
                while true {
                    let keyVal = try parseValue()
                    skipWS()
                    guard index < chars.count && chars[index] == ":" else { throw err("Expected ':' in flow mapping.") }
                    index += 1
                    let val = try parseValue()
                    let key: String
                    switch keyVal {
                    case .string(let s): key = s
                    default: key = dpJSString(keyVal)
                    }
                    obj.set(key, val)
                    skipWS()
                    if index < chars.count && chars[index] == "}" { index += 1; break }
                    guard index < chars.count && chars[index] == "," else { throw err("Expected ',' or '}' in flow mapping.") }
                    index += 1
                }
                v = obj
            }
        } else if c == "\"" {
            let rest = String(chars[index...])
            let s = try dpParseDoubleQuoted(rest, line: line, slug: slug)
            // advance past closing quote (approx: re-scan)
            index += 1
            while index < chars.count {
                if chars[index] == "\\" { index += 2; continue }
                if chars[index] == "\"" { index += 1; break }
                index += 1
            }
            v = .string(s)
        } else if c == "'" {
            let rest = String(chars[index...])
            let s = try dpParseSingleQuoted(rest, line: line, slug: slug)
            index += 1
            while index < chars.count {
                if chars[index] == "'" {
                    if index + 1 < chars.count && chars[index + 1] == "'" { index += 2; continue }
                    index += 1; break
                }
                index += 1
            }
            v = .string(s)
        } else if c == "*" {
            index += 1
            var name = ""
            while index < chars.count && !",]} ".contains(chars[index]) { name.append(chars[index]); index += 1 }
            guard let av = anchors[name] else { throw err("Unknown alias '\(name)'.") }
            v = av
        } else {
            var token = ""
            while index < chars.count {
                let ch = chars[index]
                if ch == "," || ch == "]" || ch == "}" { break }
                if ch == ":" {
                    let n = index + 1
                    if n >= chars.count || ",]} ".contains(chars[n]) { break }
                }
                if ch == "#" && index > 0 && chars[index - 1] == " " { break }
                token.append(ch)
                index += 1
            }
            let t = token.trimmingCharacters(in: .whitespaces)
            v = t.isEmpty ? .null : dpYAMLResolvePlain(t)
        }
        if let a = anchor {
            anchors[a] = v
            // NOTE: anchors is a copy; caller re-reads via inout only at init.
            // Mutations here are lost for later aliases in the same flow value,
            // except the local copy is kept for the rest of this parse.
        }
        return v
    }
}

func dpParseYAML(_ text: String, slug: String) throws -> DPValue {
    let parser = DPYAMLParser(text: text, slug: slug)
    do {
        return try parser.parseDocument()
    } catch let e as EngineError {
        throw e
    } catch {
        throw EngineError.invalidInput(slug: slug, message: "Invalid YAML: \(error)")
    }
}
