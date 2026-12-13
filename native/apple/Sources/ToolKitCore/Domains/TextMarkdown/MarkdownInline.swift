import Foundation

final class MDInlineParser {
    let s: [UnicodeScalar]
    let plain: Bool
    var i = 0

    init(_ text: String, plain: Bool = false) {
        s = Array(text.unicodeScalars)
        self.plain = plain
    }

    init(scalars: [UnicodeScalar], plain: Bool = false) {
        s = scalars
        self.plain = plain
    }

    func sub(_ a: Int, _ b: Int) -> String {
        String(String.UnicodeScalarView(s[a..<b]))
    }

    func runLength(at index: Int, char: UnicodeScalar) -> Int {
        var n = 0
        while index + n < s.count, s[index + n] == char { n += 1 }
        return n
    }

    func isWS(_ scalar: UnicodeScalar) -> Bool { TM.isJSWhitespace(scalar) }

    func isAlnum(_ scalar: UnicodeScalar) -> Bool {
        TM.isLetter(scalar) || TM.isNumberScalar(scalar)
    }

    func escapeChar(_ scalar: UnicodeScalar) -> String {
        if plain { return String(scalar) }
        switch scalar.value {
        case 0x26: return "&amp;"
        case 0x3C: return "&lt;"
        case 0x3E: return "&gt;"
        default: return String(scalar)
        }
    }

    func findCodeClose(from: Int, run: Int) -> Int? {
        var j = from
        while j < s.count {
            if s[j].value == 0x60 {
                let n = runLength(at: j, char: s[j])
                if n == run { return j }
                j += n
            } else { j += 1 }
        }
        return nil
    }

    func closerValid(at index: Int, run: Int, char: UnicodeScalar) -> Bool {
        guard index > 0, !isWS(s[index - 1]) else { return false }
        if char.value == 0x5F {
            let prevAlnum = isAlnum(s[index - 1])
            let after = index + run
            let nextAlnum = after < s.count && isAlnum(s[after])
            if prevAlnum && nextAlnum { return false }
        }
        return true
    }

    func findClosingRun(from: Int, char: UnicodeScalar, minLen: Int) -> (start: Int, len: Int)? {
        var j = from
        while j < s.count {
            let c = s[j]
            if c.value == 0x5C { j += 2; continue }
            if c.value == 0x60 {
                let n = runLength(at: j, char: c)
                if let close = findCodeClose(from: j + n, run: n) { j = close + n } else { j += n }
                continue
            }
            if c == char {
                let n = runLength(at: j, char: c)
                if n >= minLen, closerValid(at: j, run: n, char: char) { return (j, n) }
                j += n
                continue
            }
            j += 1
        }
        return nil
    }

    func parseAll() -> String {
        var out = ""
        while i < s.count {
            let ch = s[i]
            switch ch.value {
            case 0x5C: // backslash
                if i + 1 < s.count, s[i + 1].value == 0x0A {
                    out += plain ? "\n" : "<br>"
                    i += 2
                } else if i + 1 < s.count, isASCIIPunct(s[i + 1]) {
                    out += escapeChar(s[i + 1])
                    i += 2
                } else {
                    out += "\\"
                    i += 1
                }
            case 0x60: // code span
                let n = runLength(at: i, char: ch)
                if let close = findCodeClose(from: i + n, run: n) {
                    var content = sub(i + n, close).replacingOccurrences(of: "\n", with: " ")
                    if content.hasPrefix(" "), content.hasSuffix(" "),
                       content.trimmingCharacters(in: CharacterSet(charactersIn: " ")) != "" {
                        content = String(content.dropFirst().dropLast())
                    }
                    out += plain ? content : "<code>\(TMMD.escapeHTML(content))</code>"
                    i = close + n
                } else {
                    out += sub(i, i + n)
                    i += n
                }
            case 0x21: // !
                if i + 1 < s.count, s[i + 1].value == 0x5B, let (html, end) = tryLink(at: i + 1, isImage: true) {
                    out += html; i = end
                } else {
                    out += "!"
                    i += 1
                }
            case 0x5B: // [
                if let (html, end) = tryLink(at: i, isImage: false) {
                    out += html; i = end
                } else {
                    out += "["
                    i += 1
                }
            case 0x3C: // <
                if let (html, end) = tryAngleAutolinkOrHTML(at: i) {
                    out += html; i = end
                } else {
                    out += plain ? "<" : "&lt;"
                    i += 1
                }
            case 0x26: // &
                out += parseEntity(at: i)
            case 0x2A, 0x5F: // * _
                out += parseEmphasis(char: ch)
            case 0x7E: // ~
                out += parseStrikethrough()
            case 0x20: // space run (hard break when >=2 before newline)
                let n = runLength(at: i, char: ch)
                if i + n < s.count, s[i + n].value == 0x0A, n >= 2 {
                    out += plain ? "\n" : "<br>"
                    i += n + 1
                } else {
                    out += sub(i, i + n)
                    i += n
                }
            default:
                if let (html, end) = tryBareAutolink(at: i) {
                    out += html; i = end
                } else {
                    out += escapeChar(ch)
                    i += 1
                }
            }
        }
        return out
    }

    func isASCIIPunct(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x5E, 0x60, 0x7B...0x7E: return true
        default: return false
        }
    }

    // MARK: emphasis

    func parseEmphasis(char: UnicodeScalar) -> String {
        let start = i
        let run = runLength(at: i, char: char)
        let nextIndex = i + run
        let nextScalar: UnicodeScalar? = nextIndex < s.count ? s[nextIndex] : nil
        var openerOK = nextScalar != nil && !isWS(nextScalar!)
        if char.value == 0x5F, start > 0, isAlnum(s[start - 1]),
           let nextScalar, isAlnum(nextScalar) {
            openerOK = false
        }
        guard openerOK else {
            i += run
            return sub(start, start + run)
        }
        enum Kind { case em, strong, emStrong }
        var candidates: [(Int, Kind)] = []
        if run == 3 {
            candidates = [(3, .emStrong), (2, .strong), (1, .em)]
        } else if run >= 2 {
            candidates = [(2, .strong), (1, .em)]
        } else {
            candidates = [(1, .em)]
        }
        for (consume, kind) in candidates {
            guard let (closeStart, _) = findClosingRun(from: start + run, char: char, minLen: consume),
                  closeStart > start + consume else { continue }
            let inner = MDInlineParser(scalars: Array(s[(start + consume)..<closeStart]), plain: plain).parseAll()
            i = closeStart + consume
            if plain { return inner }
            switch kind {
            case .em: return "<em>\(inner)</em>"
            case .strong: return "<strong>\(inner)</strong>"
            case .emStrong: return "<em><strong>\(inner)</strong></em>"
            }
        }
        i += run
        return sub(start, start + run)
    }

    func parseStrikethrough() -> String {
        let start = i
        let run = runLength(at: i, char: s[i])
        let nextIndex = i + run
        guard run >= 2, nextIndex < s.count, !isWS(s[nextIndex]),
              let (closeStart, _) = findClosingRun(from: nextIndex, char: s[i], minLen: 2),
              closeStart > start + 2 else {
            i += 1
            return "~"
        }
        let inner = MDInlineParser(scalars: Array(s[(start + 2)..<closeStart]), plain: plain).parseAll()
        i = closeStart + 2
        return plain ? inner : "<del>\(inner)</del>"
    }

    // MARK: entities

    func parseEntity(at start: Int) -> String {
        var j = start + 1
        guard j < s.count else { i += 1; return plain ? "&" : "&amp;" }
        if s[j].value == 0x23 { // #
            j += 1
            var value = 0
            var digits = 0
            var hex = false
            if j < s.count, s[j].value == 0x78 || s[j].value == 0x58 {
                hex = true; j += 1
            }
            while j < s.count {
                let v = s[j].value
                let digit: Int
                if v >= 0x30, v <= 0x39 { digit = Int(v - 0x30) }
                else if hex, v >= 0x41, v <= 0x46 { digit = Int(v - 0x41 + 10) }
                else if hex, v >= 0x61, v <= 0x66 { digit = Int(v - 0x61 + 10) }
                else { break }
                value = value * (hex ? 16 : 10) + digit
                digits += 1
                j += 1
                if value > 0x7FFFFFFF { break }
            }
            if digits > 0, j < s.count, s[j].value == 0x3B {
                i = j + 1
                if value == 0 || value > 0x10FFFF || UnicodeScalar(value) == nil {
                    return plain ? "\u{FFFD}" : "\u{FFFD}"
                }
                let scalar = UnicodeScalar(value)!
                return escapeChar(scalar)
            }
            i += 1
            return plain ? "&" : "&amp;"
        }
        var k = j
        while k < s.count {
            let v = s[k].value
            if (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) { k += 1 } else { break }
        }
        if k > j, k < s.count, s[k].value == 0x3B {
            i = k + 1
            return sub(start, k + 1)
        }
        i += 1
        return plain ? "&" : "&amp;"
    }

    // MARK: links

    func tryLink(at bracket: Int, isImage: Bool) -> (String, Int)? {
        var depth = 0
        var j = bracket
        var close = -1
        while j < s.count {
            let c = s[j]
            if c.value == 0x5C { j += 2; continue }
            if c.value == 0x60 {
                let n = runLength(at: j, char: c)
                if let codeClose = findCodeClose(from: j + n, run: n) { j = codeClose + n } else { j += n }
                continue
            }
            if c.value == 0x5B { depth += 1 }
            else if c.value == 0x5D {
                depth -= 1
                if depth == 0 { close = j; break }
            }
            j += 1
        }
        guard close >= 0, close + 1 < s.count, s[close + 1].value == 0x28 else { return nil }
        var k = close + 2
        var parenDepth = 1
        var inAngle = false
        var inDouble = false
        var inSingle = false
        var endParen = -1
        while k < s.count {
            let c = s[k]
            if c.value == 0x5C, !inDouble, !inSingle { k += 2; continue }
            if c.value == 0x3C, !inDouble, !inSingle { inAngle = true }
            else if c.value == 0x3E, !inDouble, !inSingle { inAngle = false }
            else if !inAngle, c.value == 0x22 {
                if inDouble { inDouble = false }
                else if !inSingle, k == close + 2 || isWS(s[k - 1]) { inDouble = true }
            }
            else if !inAngle, c.value == 0x27 {
                if inSingle { inSingle = false }
                else if !inDouble, k == close + 2 || isWS(s[k - 1]) { inSingle = true }
            }
            else if !inAngle, !inDouble, !inSingle, c.value == 0x28 { parenDepth += 1 }
            else if !inAngle, !inDouble, !inSingle, c.value == 0x29 {
                parenDepth -= 1
                if parenDepth == 0 { endParen = k; break }
            }
            k += 1
        }
        guard endParen >= 0 else { return nil }
        let rawDest = TM.jsTrim(sub(close + 2, endParen))
        guard let (url, title) = parseDestination(rawDest) else { return nil }
        let labelScalars = Array(s[(bracket + 1)..<close])
        let labelHTML = MDInlineParser(scalars: labelScalars, plain: plain).parseAll()
        if plain { return (labelHTML, endParen + 1) }
        let titleAttr = title.map { " title=\"\(TMMD.escapeHTML($0))\"" } ?? ""
        if isImage {
            let alt = MDInlineParser(scalars: labelScalars, plain: true).parseAll()
            return ("<img src=\"\(TMMD.escapeAttrHref(url))\" alt=\"\(TMMD.escapeAttrHref(alt))\"\(titleAttr)>", endParen + 1)
        }
        return ("<a href=\"\(TMMD.escapeAttrHref(url))\"\(titleAttr)>\(labelHTML)</a>", endParen + 1)
    }

    func parseDestination(_ raw: String) -> (url: String, title: String?)? {
        var rest = raw
        let url: String
        if rest.hasPrefix("<") {
            guard let gt = rest.firstIndex(of: ">") else { return nil }
            url = String(rest[rest.index(after: rest.startIndex)..<gt])
            rest = TM.jsTrim(String(rest[rest.index(after: gt)...]))
        } else {
            var end = rest.endIndex
            for (offset, scalar) in rest.unicodeScalars.enumerated() {
                if scalar.value == 0x20 || scalar.value == 0x09 || scalar.value == 0x0A {
                    end = rest.index(rest.startIndex, offsetBy: offset)
                    break
                }
            }
            url = String(rest[..<end])
            rest = TM.jsTrim(String(rest[end...]))
        }
        if rest.isEmpty { return (url, nil) }
        let scalars = Array(rest.unicodeScalars)
        let first = scalars.first!, last = scalars.last!
        if scalars.count >= 2,
           (first.value == 0x22 && last.value == 0x22)
            || (first.value == 0x27 && last.value == 0x27)
            || (first.value == 0x28 && last.value == 0x29) {
            return (url, String(String.UnicodeScalarView(scalars[1..<(scalars.count - 1)])))
        }
        return nil
    }

    // MARK: angle autolinks and raw HTML

    func tryAngleAutolinkOrHTML(at start: Int) -> (String, Int)? {
        guard start + 1 < s.count else { return nil }
        if sub(start, min(start + 4, s.count)) == "<!--" {
            guard let close = findSequence("-->", from: start + 4) else { return nil }
            let end = close + 3
            return (plain ? "" : sub(start, end), end)
        }
        guard let gt = findScalar(0x3E, from: start + 1) else { return nil }
        let inner = sub(start + 1, gt)
        if isSchemeAutolink(inner) {
            if plain { return (inner, gt + 1) }
            return ("<a href=\"\(TMMD.escapeAttrHref(inner))\">\(TMMD.escapeText(inner))</a>", gt + 1)
        }
        if isEmailText(inner) {
            if plain { return (inner, gt + 1) }
            return ("<a href=\"mailto:\(TMMD.escapeAttrHref(inner))\">\(TMMD.escapeText(inner))</a>", gt + 1)
        }
        let next = s[start + 1]
        let tagStart = isLetterScalar(next)
            || (next.value == 0x2F && start + 2 < s.count && isLetterScalar(s[start + 2]))
            || next.value == 0x21 || next.value == 0x3F
        guard tagStart else { return nil }
        return (plain ? "" : sub(start, gt + 1), gt + 1)
    }

    func findSequence(_ seq: String, from: Int) -> Int? {
        let needle = Array(seq.unicodeScalars)
        guard !needle.isEmpty else { return from }
        var j = from
        while j + needle.count <= s.count {
            if Array(s[j..<(j + needle.count)]) == needle { return j }
            j += 1
        }
        return nil
    }

    func findScalar(_ value: UInt32, from: Int) -> Int? {
        var j = from
        while j < s.count {
            if s[j].value == value { return j }
            j += 1
        }
        return nil
    }

    func isLetterScalar(_ scalar: UnicodeScalar) -> Bool {
        (scalar.value >= 0x41 && scalar.value <= 0x5A) || (scalar.value >= 0x61 && scalar.value <= 0x7A)
    }

    func isSchemeAutolink(_ inner: String) -> Bool {
        let scalars = Array(inner.unicodeScalars)
        guard scalars.count >= 3, isLetterScalar(scalars[0]) else { return false }
        var j = 1
        while j < scalars.count {
            let v = scalars[j].value
            if v == 0x3A { // :
                return j >= 2 && j + 1 <= scalars.count - 1
                    && !scalars[(j + 1)...].contains { isWS($0) || $0.value == 0x3C }
            }
            if isLetterScalar(scalars[j]) || (v >= 0x30 && v <= 0x39) || v == 0x2B || v == 0x2D || v == 0x2E {
                j += 1
            } else { return false }
        }
        return false
    }

    func isEmailText(_ inner: String) -> Bool { emailAutolinkLength(in: inner) == inner.unicodeScalars.count && inner.contains("@") }

    func emailAutolinkLength(in text: String) -> Int {
        let scalars = Array(text.unicodeScalars)
        return emailLength(scalars, from: 0, end: scalars.count) ?? 0
    }

    func emailLength(_ scalars: [UnicodeScalar], from start: Int, end: Int) -> Int? {
        var j = start
        func isLocal(_ v: UInt32) -> Bool {
            (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
                || v == 0x2E || v == 0x5F || v == 0x25 || v == 0x2B || v == 0x2D
        }
        while j < end, isLocal(scalars[j].value) { j += 1 }
        guard j > start, j < end, scalars[j].value == 0x40 else { return nil }
        let domainStart = j + 1
        var k = domainStart
        func isDomain(_ v: UInt32) -> Bool {
            (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || v == 0x2D || v == 0x2E
        }
        while k < end, isDomain(scalars[k].value) { k += 1 }
        var domainEnd = k
        while domainEnd > domainStart {
            let v = scalars[domainEnd - 1].value
            if v == 0x2E || v == 0x2D { domainEnd -= 1 } else { break }
        }
        guard domainEnd > domainStart else { return nil }
        let domain = scalars[domainStart..<domainEnd]
        guard let lastDot = domain.lastIndex(where: { $0.value == 0x2E }), lastDot > domain.startIndex else { return nil }
        let tld = domain[(lastDot + 1)...]
        guard tld.count >= 2, tld.allSatisfy({ isLetterScalar($0) }) else { return nil }
        return domainEnd - start
    }

    // MARK: bare GFM autolinks

    func tryBareAutolink(at start: Int) -> (String, Int)? {
        let boundaryOK: Bool
        if start == 0 {
            boundaryOK = true
        } else {
            let prev = s[start - 1]
            boundaryOK = isWS(prev) || [0x28, 0x5B, 0x7B, 0x3C, 0x22, 0x27, 0x2A, 0x7E].contains(prev.value)
        }
        guard boundaryOK else { return nil }
        let ch = s[start]
        // scheme or www.
        if isLetterScalar(ch) {
            let rest = String(String.UnicodeScalarView(s[start...]))
            let lower = rest.lowercased()
            var prefixLen = 0
            var isWWW = false
            if lower.hasPrefix("http://") { prefixLen = 7 }
            else if lower.hasPrefix("https://") { prefixLen = 8 }
            else if lower.hasPrefix("www.") { prefixLen = 4; isWWW = true }
            if prefixLen > 0 {
                var end = start
                while end < s.count, !isWS(s[end]), s[end].value != 0x3C { end += 1 }
                var candidateEnd = end
                func sliceText() -> [UnicodeScalar] { Array(s[start..<candidateEnd]) }
                while candidateEnd > start {
                    let last = s[candidateEnd - 1].value
                    if [0x2E, 0x2C, 0x3B, 0x3A, 0x21, 0x3F].contains(last) { candidateEnd -= 1 } else { break }
                }
                while candidateEnd > start + prefixLen, s[candidateEnd - 1].value == 0x29 {
                    let open = sliceText().filter { $0.value == 0x28 }.count
                    let close = sliceText().filter { $0.value == 0x29 }.count
                    if close > open { candidateEnd -= 1 } else { break }
                }
                let candidate = sub(start, candidateEnd)
                if candidateEnd > start + prefixLen {
                    if isWWW {
                        let after = candidate.dropFirst(4)
                        if after.contains(".") {
                            let href = "http://" + candidate
                            if plain { return (candidate, candidateEnd) }
                            return ("<a href=\"\(TMMD.escapeAttrHref(href))\">\(TMMD.escapeText(candidate))</a>", candidateEnd)
                        }
                    } else {
                        if plain { return (candidate, candidateEnd) }
                        return ("<a href=\"\(TMMD.escapeAttrHref(candidate))\">\(TMMD.escapeText(candidate))</a>", candidateEnd)
                    }
                }
                return nil
            }
        }
        // bare email
        if isAlnum(ch), let length = emailLength(s, from: start, end: s.count), length > 0 {
            var candidateEnd = start + length
            while candidateEnd > start {
                let last = s[candidateEnd - 1].value
                if [0x2E, 0x2C, 0x3B, 0x3A, 0x21, 0x3F].contains(last) { candidateEnd -= 1 } else { break }
            }
            guard candidateEnd == start + length || candidateEnd > start else { return nil }
            let candidate = sub(start, candidateEnd)
            if plain { return (candidate, candidateEnd) }
            return ("<a href=\"mailto:\(TMMD.escapeAttrHref(candidate))\">\(TMMD.escapeText(candidate))</a>", candidateEnd)
        }
        return nil
    }
}
