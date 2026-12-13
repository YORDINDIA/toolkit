import Foundation

// Native implementations for the encoding package (Wave 1).

private let legacySlugs: Set<String> = ["base64", "base64-decode", "url-encoder", "url-decoder", "html-entities"]
private let textLimitBytes = 10 * 1024 * 1024

private func invalid(_ input: ToolInput, _ message: String) -> EngineError {
    .invalidInput(slug: input.slug, message: message)
}

private func requiredWebText(_ input: ToolInput) throws -> String {
    guard let text = input.text else {
        throw invalid(input, "Text input is required.")
    }
    return text
}

private func checkLimit(_ input: ToolInput, _ text: String) throws {
    if text.utf8.count > textLimitBytes {
        throw EngineError.tooLarge(slug: input.slug, message: "Choose text no larger than 10 MiB.")
    }
}

private func webText(_ input: ToolInput) throws -> String {
    let text = try requiredWebText(input)
    try checkLimit(input, text)
    return text
}

private func legacyRequiredText(_ input: ToolInput) throws -> String {
    guard let text = input.text else {
        throw invalid(input, "Enter text first.")
    }
    return text
}

private func legacyRun(_ tool: LocalTool, _ input: ToolInput, decode: Bool = false, dataURL: Bool = false, fullURI: Bool = false) throws -> ToolOutput {
    let text = try legacyRequiredText(input)
    do {
        return .text(try tool.run(text, decode: decode, dataURL: dataURL, fullURI: fullURI))
    } catch let error as LocalTool.Problem {
        let message = error.errorDescription ?? "Invalid input."
        if message.contains("no larger") {
            throw EngineError.tooLarge(slug: input.slug, message: message)
        }
        throw invalid(input, message)
    }
}

private func fromBytes(_ bytes: [UInt8]) -> String {
    // TextDecoder consumes a leading UTF-8 BOM.
    let body = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(bytes.dropFirst(3)) : bytes
    return String(decoding: body, as: UTF8.self)
}

private func hexLower(_ value: Int, width: Int) -> String {
    let raw = String(value, radix: 16)
    return String(repeating: "0", count: max(0, width - raw.count)) + raw
}

private func hexUpper(_ value: Int, width: Int) -> String {
    hexLower(value, width: width).uppercased()
}

private func parseIntRadix(_ token: String, radix: Int) -> Int? {
    let scalars = Array(token.unicodeScalars)
    var index = 0
    var negative = false
    if index < scalars.count, scalars[index].value == 43 || scalars[index].value == 45 {
        negative = scalars[index].value == 45
        index += 1
    }
    var value = 0
    var digits = 0
    while index < scalars.count {
        let scalar = scalars[index]
        let digit: Int
        switch scalar.value {
        case 48...57: digit = Int(scalar.value - 48)
        case 65...90: digit = Int(scalar.value - 65) + 10
        case 97...122: digit = Int(scalar.value - 97) + 10
        default: return digits > 0 ? (negative ? -value : value) : nil
        }
        if digit >= radix {
            return digits > 0 ? (negative ? -value : value) : nil
        }
        digits += 1
        if value < 1_000_000 {
            value = value * radix + digit
        }
        index += 1
    }
    guard digits > 0 else { return nil }
    return negative ? -value : value
}

private func splitByteTokens(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    for scalar in text.unicodeScalars {
        if scalar.value == 44 || LocalTool.jsWhitespace.contains(scalar) {
            if !current.isEmpty { tokens.append(current); current = "" }
        } else {
            current.append(Character(scalar))
        }
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
}

private func base32Encode(_ bytes: [UInt8]) -> String {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    var acc: UInt32 = 0
    var bits = 0
    var out = ""
    for byte in bytes {
        acc = (acc << 8) | UInt32(byte)
        bits += 8
        while bits >= 5 {
            bits -= 5
            out.append(alphabet[Int((acc >> UInt32(bits)) & 31)])
        }
        acc &= bits == 0 ? 0 : ((UInt32(1) << UInt32(bits)) - 1)
    }
    if bits > 0 {
        out.append(alphabet[Int((acc << UInt32(5 - bits)) & 31)])
    }
    while out.count % 8 != 0 { out += "=" }
    return out
}

private func base32Decode(_ value: String, input: ToolInput) throws -> [UInt8] {
    var clean = value.uppercased(with: Locale(identifier: "en_US_POSIX"))
    while clean.last == "=" { clean.removeLast() }
    clean = String(clean.unicodeScalars.filter { !LocalTool.jsWhitespace.contains($0) })
    let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    var bytes: [UInt8] = []
    var acc: UInt32 = 0
    var bits = 0
    for ch in clean {
        guard let index = alphabet.firstIndex(of: ch) else {
            throw invalid(input, "Invalid Base32 character \"\(ch)\".")
        }
        let digit = UInt32(alphabet.distance(from: alphabet.startIndex, to: index))
        acc = (acc << 5) | digit
        bits += 5
        if bits >= 8 {
            bits -= 8
            bytes.append(UInt8((acc >> UInt32(bits)) & 0xFF))
        }
        acc &= bits == 0 ? 0 : ((UInt32(1) << UInt32(bits)) - 1)
    }
    return bytes
}

private func toMorse(_ text: String) -> String {
    let upper = text.uppercased(with: Locale(identifier: "en_US_POSIX"))
    let words = upper.split(separator: " ", omittingEmptySubsequences: false)
    return words.map { word in
        word.unicodeScalars.compactMap { EncodingTables.morse[$0] }.joined(separator: " ")
    }.joined(separator: " / ")
}

private func decodeMorse(_ code: String) -> String {
    // Split on the literal word separator, then on whitespace runs.
    var words: [[String]] = [[]]
    var token = ""
    var i = code.startIndex
    func flushToken() {
        if !token.isEmpty { words[words.count - 1].append(token); token = "" }
    }
    while i < code.endIndex {
        let rest = code[i...]
        if rest.hasPrefix(" / ") {
            flushToken()
            words.append([])
            i = code.index(i, offsetBy: 3)
        } else if code[i].isWhitespace || LocalTool.jsWhitespace.contains(code[i].unicodeScalars.first!) {
            flushToken()
            i = code.index(after: i)
        } else {
            token.append(code[i])
            i = code.index(after: i)
        }
    }
    flushToken()
    return words.map { word in
        word.map { EncodingTables.morseReverse[$0] ?? "?" }.joined()
    }.joined(separator: " ")
}

private func queryOf(_ input: ToolInput) -> String {
    let query = input.options.string("query", default: "")
    if !query.isEmpty { return query }
    return (input.text ?? "").trimmingCharacters(in: LocalTool.jsWhitespace)
}

private func isTrackingKey(_ key: String) -> Bool {
    let lower = key.lowercased()
    if lower.hasPrefix("utm_") { return true }
    return ["fbclid", "gclid", "gbraid", "wbraid", "mc_cid", "mc_eid", "igshid", "ref", "ref_src"].contains(lower)
}

public struct EncodingEngine: ToolEngine {
    public let slug: String
    public init(slug: String) { self.slug = slug }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        switch slug {
        case "base64", "base64-decode":
            return try runBase64(input)
        case "url-encoder", "url-decoder":
            return try runLegacyURL(input)
        case "html-entities":
            let mode = input.options.string("mode", default: "html-entities")
            if mode == "html-decode" { return .text(try decodeHTMLEntities(input)) }
            var out = try legacyRun(.htmlEntities, input)
            out.preview = PreviewPayload(kind: .html, text: out.text, html: out.text)
            return out
        case "html-decode":
            return .text(try decodeHTMLEntities(input))
        case "hex-encoder", "hex-decoder", "binary-converter", "ascii-converter", "octal-converter",
             "unicode-converter", "code-point-converter", "base32-encoder", "rot13", "morse-code":
            return .text(try runEncodeFamily(input))
        case "unicode-inspector":
            return try runUnicodeInspector(input)
        case "ascii-table":
            return .text(asciiTableText())
        case "http-status", "http-headers-reference", "mime-lookup":
            return try runHTTPTables(input)
        case "number-base-converter":
            return try runNumberBase(input)
        case "timestamp-converter", "unix-timestamp":
            return try runTimestamp(input)
        case "url-parser", "url-cleaner", "utm-cleaner", "query-string-builder",
             "query-string-parser", "utm-builder":
            return try runURLFamily(input)
        default:
            throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    private func runBase64(_ input: ToolInput) throws -> ToolOutput {
        let mode = input.options.string("mode", default: input.slug == "base64-decode" ? "decode" : "encode")
        let dataURL = input.options.bool("dataUrl") || input.options.bool("dataURL")
        return try legacyRun(.base64, input, decode: mode == "decode", dataURL: dataURL)
    }

    private func runLegacyURL(_ input: ToolInput) throws -> ToolOutput {
        let mode = input.options.string("mode", default: "")
        let fullURI = mode == "uri" || input.options.bool("fullURI") || input.options.bool("fullUri")
        if input.slug == "url-decoder" || mode == "url-decoder" || mode == "decode" {
            return try legacyRun(.urlDecode, input, fullURI: fullURI)
        }
        return try legacyRun(.urlEncode, input, fullURI: fullURI)
    }

    private func decodeHTMLEntities(_ input: ToolInput) throws -> String {
        let text = try webText(input)
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
            "copy": "©", "reg": "®", "trade": "™", "hellip": "…", "mdash": "—", "ndash": "–",
        ]
        var result = ""
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            if scalars[i].value != 38 {
                result.append(Character(scalars[i]))
                i += 1
                continue
            }
            // Match &(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);
            var j = i + 1
            var code = ""
            if j < scalars.count, scalars[j].value == 35 {
                code.append("&")
                j += 1
                if j < scalars.count, scalars[j].value == 120 {
                    code.append("x")
                    j += 1
                    var digits = ""
                    while j < scalars.count, isASCIIHex(scalars[j]) {
                        digits.append(Character(scalars[j])); j += 1
                    }
                    guard !digits.isEmpty, j < scalars.count, scalars[j].value == 59 else {
                        result.append("&"); i += 1; continue
                    }
                    let value = Int64(digits, radix: 16) ?? Int64.max
                    result.append(try htmlCodePoint(value, input: input))
                    i = j + 1
                    continue
                }
                var digits = ""
                while j < scalars.count, (48...57).contains(scalars[j].value) {
                    digits.append(Character(scalars[j])); j += 1
                }
                guard !digits.isEmpty, j < scalars.count, scalars[j].value == 59 else {
                    result.append("&"); i += 1; continue
                }
                let value = Int64(digits) ?? Int64.max
                result.append(try htmlCodePoint(value, input: input))
                i = j + 1
                continue
            }
            var name = ""
            while j < scalars.count, isASCIILetter(scalars[j]) {
                name.append(Character(scalars[j])); j += 1
            }
            guard !name.isEmpty, j < scalars.count, scalars[j].value == 59 else {
                result.append("&"); i += 1; continue
            }
            _ = code
            result += named[name] ?? "&\(name);"
            i = j + 1
        }
        return result
    }

    private func htmlCodePoint(_ value: Int64, input: ToolInput) throws -> Character {
        guard value >= 0, value <= 0x10FFFF else {
            throw invalid(input, "Invalid code point \(value)")
        }
        if let scalar = UnicodeScalar(UInt32(value)) {
            return Character(scalar)
        }
        return "\u{FFFD}"
    }

    private func isASCIIHex(_ scalar: UnicodeScalar) -> Bool {
        (48...57).contains(scalar.value) || (65...70).contains(scalar.value) || (97...102).contains(scalar.value)
    }

    private func isASCIILetter(_ scalar: UnicodeScalar) -> Bool {
        (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
    }

    private func effectiveFamilySlug(_ input: ToolInput) -> String {
        let family: Set<String> = ["hex-encoder", "hex-decoder", "binary-converter", "ascii-converter",
                                   "octal-converter", "unicode-converter", "code-point-converter",
                                   "base32-encoder", "rot13", "morse-code", "unicode-inspector", "ascii-table"]
        let mode = input.options.string("mode", default: "")
        if family.contains(mode) { return mode }
        return slug
    }

    private func resolvedDecode(_ input: ToolInput, defaultDecode: Bool) -> Bool {
        let direction = input.options.string("direction", default: "")
        if direction == "decode" { return true }
        if direction == "encode" { return false }
        let mode = input.options.string("mode", default: "")
        if mode == "decode" { return true }
        if mode == "encode" { return false }
        if mode == "hex-decoder" { return true }
        return defaultDecode
    }

    private func runEncodeFamily(_ input: ToolInput) throws -> String {
        let effective = effectiveFamilySlug(input)
        let bidirectional: Set<String> = ["binary-converter", "ascii-converter", "octal-converter",
                                          "unicode-converter", "code-point-converter", "base32-encoder", "morse-code"]
        let decode: Bool
        if effective == "hex-decoder" {
            decode = true
        } else if effective == "hex-encoder" {
            decode = false
        } else if bidirectional.contains(effective) {
            decode = resolvedDecode(input, defaultDecode: false)
        } else {
            decode = false
        }

        switch effective {
        case "rot13":
            let text = try webText(input)
            return String(text.unicodeScalars.map { scalar -> Character in
                switch scalar.value {
                case 65...90: return Character(UnicodeScalar(UInt32((scalar.value - 65 + 13) % 26 + 65))!)
                case 97...122: return Character(UnicodeScalar(UInt32((scalar.value - 97 + 13) % 26 + 97))!)
                default: return Character(scalar)
                }
            })
        case "morse-code":
            let text = try webText(input)
            return decode ? decodeMorse(text) : toMorse(text)
        case "base32-encoder":
            let text = try webText(input)
            if decode {
                return fromBytes(try base32Decode(text, input: input))
            }
            return base32Encode(Array(text.utf8))
        case "hex-encoder", "hex-decoder":
            let text = try webText(input)
            if !decode {
                return Array(text.utf8).map { hexLower(Int($0), width: 2) }.joined()
            }
            let cleanScalars = text.unicodeScalars.filter { $0.value != 58 && !LocalTool.jsWhitespace.contains($0) }
            let clean = String(String.UnicodeScalarView(cleanScalars))
            let cleanBytes = Array(clean.utf8)
            let valid = cleanBytes.allSatisfy { isHexDigitByte($0) }
            guard valid, cleanBytes.count % 2 == 0 else {
                throw invalid(input, "Invalid hex: use pairs of hexadecimal digits.")
            }
            var bytes: [UInt8] = []
            var i = 0
            while i < cleanBytes.count {
                bytes.append(hexNibbleValue(cleanBytes[i]) * 16 + hexNibbleValue(cleanBytes[i + 1]))
                i += 2
            }
            return fromBytes(bytes)
        case "binary-converter", "ascii-converter", "octal-converter":
            let text = try webText(input)
            let radix = effective == "binary-converter" ? 2 : effective == "octal-converter" ? 8 : 10
            if !decode {
                return Array(text.utf8).map { byte -> String in
                    let raw = String(byte, radix: radix)
                    if effective == "binary-converter" {
                        return String(repeating: "0", count: max(0, 8 - raw.count)) + raw
                    }
                    return raw
                }.joined(separator: " ")
            }
            var bytes: [UInt8] = []
            for token in splitByteTokens(text) {
                guard let value = parseIntRadix(token, radix: radix), (0...255).contains(value) else {
                    throw invalid(input, "Invalid byte value \"\(token)\".")
                }
                bytes.append(UInt8(value))
            }
            return fromBytes(bytes)
        case "unicode-converter", "code-point-converter":
            let text = try webText(input)
            if !decode {
                if effective == "code-point-converter" {
                    return text.unicodeScalars.map { "U+" + hexUpper(Int($0.value), width: 4) }.joined(separator: " ")
                }
                // Matches the web encoder, including its surrogate-pair arithmetic.
                return text.unicodeScalars.map { scalar -> String in
                    let cp = Int(scalar.value)
                    if cp > 0xFFFF {
                        let high = (cp - 0x10000) >> 10
                        let low = cp & 0x3FF
                        return "\\u" + hexLower(high, width: 4) + "\\u" + hexLower(low, width: 4)
                    }
                    return "\\u" + hexLower(cp, width: 4)
                }.joined()
            }
            if effective == "code-point-converter" {
                var result = ""
                var found = false
                let scalars = Array(text.unicodeScalars)
                var i = 0
                while i + 1 < scalars.count {
                    if scalars[i].value == 85, scalars[i + 1].value == 43 {
                        var j = i + 2
                        var digits = ""
                        while j < scalars.count, isASCIIHex(scalars[j]), digits.count < 6 {
                            digits.append(Character(scalars[j])); j += 1
                        }
                        if digits.count >= 4 {
                            found = true
                            let value = Int(digits, radix: 16)!
                            guard value <= 0x10FFFF else {
                                throw invalid(input, "Invalid code point \(value)")
                            }
                            if let scalar = UnicodeScalar(UInt32(value)) {
                                result.append(Character(scalar))
                            } else {
                                result.append("\u{FFFD}")
                            }
                            i = j
                            continue
                        }
                    }
                    i += 1
                }
                guard found else {
                    throw invalid(input, "No Unicode escapes or code points found.")
                }
                return result
            }
            var units: [UInt16] = []
            let scalars = Array(text.unicodeScalars)
            var i = 0
            while i + 5 < scalars.count {
                if scalars[i].value == 92, scalars[i + 1].value == 117,
                   scalars[i + 2...i + 5].allSatisfy(isASCIIHex) {
                    let digits = String(scalars[i + 2...i + 5].map(Character.init))
                    units.append(UInt16(Int(digits, radix: 16)!))
                    i += 6
                } else {
                    i += 1
                }
            }
            guard !units.isEmpty else {
                throw invalid(input, "No Unicode escapes or code points found.")
            }
            return String(decoding: units, as: UTF16.self)
        default:
            throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    private func runUnicodeInspector(_ input: ToolInput) throws -> ToolOutput {
        let text = try webText(input)
        var rows: [String] = []
        var index = 0
        for scalar in text.unicodeScalars {
            let cp = Int(scalar.value)
            let utf8Hex = Array(String(scalar).utf8).map { hexUpper(Int($0), width: 2) }.joined(separator: " ")
            let kind: String
            if LocalTool.jsWhitespace.contains(scalar) {
                kind = "whitespace"
            } else {
                let category = scalar.properties.generalCategory
                switch category {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
                    kind = "letter"
                case .decimalNumber, .letterNumber, .otherNumber:
                    kind = "number"
                case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
                     .initialPunctuation, .finalPunctuation, .otherPunctuation:
                    kind = "punctuation"
                default:
                    kind = "symbol"
                }
            }
            let indexText = String(index)
            let padded = String(repeating: " ", count: max(0, 4 - indexText.count)) + indexText
            rows.append("\(padded)  \(Character(scalar))\tU+\(hexUpper(cp, width: 4))\t\(utf8Hex)\t\(kind)")
            index += 1
        }
        return ToolOutput(
            text: rows.joined(separator: "\n"),
            preview: PreviewPayload.text(rows.joined(separator: "\n")),
            metadata: ["characters": .number(Double(index))]
        )
    }

    private func asciiTableText() -> String {
        var lines = ["DEC HEX OCT BIN CHR"]
        for value in 0...127 {
            let dec = String(value)
            let paddedDec = String(repeating: " ", count: max(0, 3 - dec.count)) + dec
            let hex = hexUpper(value, width: 2)
            let octRaw = String(value, radix: 8)
            let oct = String(repeating: "0", count: max(0, 3 - octRaw.count)) + octRaw
            let binRaw = String(value, radix: 2)
            let bin = String(repeating: "0", count: max(0, 8 - binRaw.count)) + binRaw
            let chr: String
            if value >= 32, value != 127, let scalar = UnicodeScalar(UInt32(value)) {
                chr = String(Character(scalar))
            } else {
                chr = "·"
            }
            lines.append("\(paddedDec)  \(hex) \(oct) \(bin) \(chr)")
        }
        return lines.joined(separator: "\n")
    }

    private func runHTTPTables(_ input: ToolInput) throws -> ToolOutput {
        let kind: String = {
            let value = input.options.string("kind", default: "")
            if ["http-status", "http-headers-reference", "mime-lookup"].contains(value) { return value }
            return slug
        }()
        switch kind {
        case "http-status":
            let query = queryOf(input).lowercased()
            let filtered = EncodingTables.httpStatus.filter { row in
                query.isEmpty || String(row.code) == query || row.name.lowercased().contains(query)
            }
            let rows = filtered.isEmpty ? EncodingTables.httpStatus : filtered
            return .text(rows.map { "\($0.code) \($0.name) — \($0.usage)" }.joined(separator: "\n"))
        case "http-headers-reference":
            let query = queryOf(input).lowercased()
            let filtered = EncodingTables.headers.filter { row in
                query.isEmpty || row.name.lowercased().contains(query) || row.description.lowercased().contains(query)
            }
            let rows = filtered.isEmpty ? EncodingTables.headers : filtered
            return .text(rows.map { "\($0.name): \($0.description)" }.joined(separator: "\n"))
        default:
            let text = try webText(input)
            let query = text.trimmingCharacters(in: LocalTool.jsWhitespace).lowercased()
            let matches = EncodingTables.mime.filter { row in
                row.ext == query || row.type == query || row.type.contains(query)
            }
            if matches.isEmpty {
                return .text("No MIME type found.")
            }
            return .text(matches.map { "\($0.ext): \($0.type)" }.joined(separator: "\n"))
        }
    }

    private func runNumberBase(_ input: ToolInput) throws -> ToolOutput {
        if let text = input.text { try checkLimit(input, text) }
        let hasValue = input.options.values["value"] != nil
        let rawValue = (hasValue ? input.options.string("value", default: "") : (input.text ?? "255"))
            .trimmingCharacters(in: LocalTool.jsWhitespace)
        let fromRaw = input.options.values["from"] != nil ? input.options.double("from", default: 10) : 10
        let from = max(2, min(36, Int(fromRaw.rounded())))
        let toRaw = input.options.values["to"] != nil ? input.options.double("to", default: 0) : 0
        let custom = max(0, min(36, Int(toRaw.rounded())))
        var lines = ["Input (base \(from)): \(rawValue)"]
        for target in [2, 8, 10, 16] {
            lines.append("base \(target): \(try baseConvert(rawValue, from: from, to: target, input: input))")
        }
        if custom >= 2 {
            lines.append("base \(custom): \(try baseConvert(rawValue, from: from, to: custom, input: input))")
        }
        let text = lines.joined(separator: "\n")
        return ToolOutput(
            text: text,
            preview: PreviewPayload.text(text),
            metadata: ["mode": .string("number-base-converter"), "from": .number(Double(from)), "input": .string(rawValue)]
        )
    }

    private func digit36(_ scalar: UnicodeScalar) -> Int? {
        switch scalar.value {
        case 48...57: return Int(scalar.value - 48)
        case 65...90: return Int(scalar.value - 65) + 10
        case 97...122: return Int(scalar.value - 97) + 10
        default: return nil
        }
    }

    private func baseConvert(_ value: String, from: Int, to: Int, input: ToolInput) throws -> String {
        let trimmed = value.trimmingCharacters(in: LocalTool.jsWhitespace)
        let negative = trimmed.hasPrefix("-")
        let unsigned = String(trimmed.drop(while: { $0 == "-" || $0 == "+" }).prefix(0)) + String(trimmed.unicodeScalars.dropFirst(negative || trimmed.hasPrefix("+") ? 1 : 0).map(Character.init))
        let parts = unsigned.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let integerPart = parts.first ?? ""
        let integerScalars = Array(integerPart.unicodeScalars)
        let integerValid = !integerScalars.isEmpty && integerScalars.allSatisfy { digit36($0) != nil }
        guard integerValid else {
            throw invalid(input, "\"\(trimmed)\" is not a base-\(from) number.")
        }
        var accumulator = BigBase10.zero
        for scalar in integerScalars {
            let lowered = Character(scalar).lowercased()
            let digit = digit36(scalar)!
            guard digit < from else {
                throw invalid(input, "Digit \"\(lowered)\" is not valid in base \(from).")
            }
            accumulator.multiplySmall(from)
            accumulator.addSmall(digit)
        }
        let digits = "0123456789abcdefghijklmnopqrstuvwxyz"
        let digitAt = { (value: Int) -> Character in digits[digits.index(digits.startIndex, offsetBy: value)] }
        var output = ""
        var remaining = accumulator
        if remaining.isZero {
            output = "0"
        } else {
            var reversed: [Character] = []
            while !remaining.isZero {
                let (quotient, remainder) = remaining.divmodSmall(to)
                reversed.append(digitAt(remainder))
                remaining = quotient
            }
            output = String(reversed.reversed())
        }
        var fractional = ""
        if parts.count > 1, !parts[1].isEmpty {
            var numerator = BigBase10.zero
            var denominator = BigBase10.one
            for scalar in parts[1].unicodeScalars {
                let lowered = Character(scalar).lowercased()
                guard let digit = digit36(scalar), digit < from else {
                    throw invalid(input, "Digit \"\(lowered)\" is not valid in base \(from).")
                }
                numerator.multiplySmall(from)
                numerator.addSmall(digit)
                denominator.multiplySmall(from)
            }
            var produced = ""
            var step = 0
            while step < 12, !numerator.isZero {
                numerator.multiplySmall(to)
                var digit = 0
                while numerator.compare(denominator) >= 0 {
                    numerator.subtract(denominator)
                    digit += 1
                }
                produced.append(digitAt(digit))
                step += 1
            }
            if !produced.isEmpty { fractional = "." + produced }
        }
        return "\(negative ? "-" : "")\(output)\(fractional)"
    }

    private func runTimestamp(_ input: ToolInput) throws -> ToolOutput {
        let mode = input.options.string("mode", default: "")
        let effective = (mode == "unix-timestamp" || mode == "timestamp-converter") ? mode : slug
        let text = try requiredWebText(input)
        try checkLimit(input, text)
        let raw = text.trimmingCharacters(in: LocalTool.jsWhitespace)
        let millis: Int64
        if effective == "unix-timestamp", raw.isEmpty {
            millis = Int64(Date().timeIntervalSince1970 * 1000)
        } else if isIntegerString(raw), let value = parseInt64(raw) {
            let isMillis: Bool
            if effective == "unix-timestamp" {
                isMillis = value >= 100_000_000_000
            } else {
                isMillis = abs(value) >= 100_000_000_000
            }
            let candidate = isMillis ? value : value * 1000
            guard abs(candidate) <= 8_640_000_000_000_000 else {
                throw invalid(input, "Cannot parse timestamp \"\(raw)\".")
            }
            millis = candidate
        } else if let parsed = parseDateStringToMillis(raw) {
            millis = parsed
        } else {
            throw invalid(input, "Cannot parse timestamp \"\(raw)\".")
        }
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        let seconds = floorDiv(millis, 1000)
        if effective == "unix-timestamp" {
            let unixText = "\(seconds)\n\(millis)\n\(formatISOMillis(millis))"
            return .text(unixText)
        }
        let fields: [(String, String)] = [
            ("iso", formatISOMillis(millis)),
            ("unixSeconds", String(seconds)),
            ("unixMilliseconds", String(millis)),
            ("utc", formatUTCString(date)),
            ("local", formatLocalString(date)),
        ]
        let outputText = fields.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        return ToolOutput(
            text: outputText,
            preview: PreviewPayload.text(outputText),
            metadata: ["valid": .number(1)]
        )
    }

    private func isIntegerString(_ raw: String) -> Bool {
        if raw.isEmpty { return false }
        var scalars = raw.unicodeScalars[...]
        if scalars.first?.value == 45 { scalars = scalars.dropFirst() }
        return !scalars.isEmpty && scalars.allSatisfy { (48...57).contains($0.value) }
    }

    private func parseInt64(_ raw: String) -> Int64? {
        Int64(raw)
    }

    private func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let quotient = a / b
        if (a % b != 0), ((a < 0) != (b < 0)) { return quotient - 1 }
        return quotient
    }

    private func formatISOMillis(_ millis: Int64) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        return formatter.string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }

    private func formatUTCString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    private func formatLocalString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "EEE MMM dd yyyy HH:mm:ss 'GMT'Z"
        let head = formatter.string(from: date)
        let zoneFormatter = DateFormatter()
        zoneFormatter.locale = Locale(identifier: "en_US_POSIX")
        zoneFormatter.timeZone = TimeZone.current
        zoneFormatter.dateFormat = "zzzz"
        var zoneName = zoneFormatter.string(from: date)
        if ["UTC", "Etc/UTC", "GMT", "Etc/GMT"].contains(TimeZone.current.identifier) {
            zoneName = "Coordinated Universal Time"
        }
        return "\(head) (\(zoneName))"
    }

    private func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        default: return 0
        }
    }

    private func daysFromCivil(year inputYear: Int, month: Int, day: Int) -> Int64 {
        var year = inputYear
        if month <= 2 { year -= 1 }
        let era = (year >= 0 ? year : year - 399) / 400
        let yoe = year - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return Int64(era * 146097 + doe - 719468)
    }

    private func parseDateStringToMillis(_ raw: String) -> Int64? {
        if let value = parseISODateString(raw) { return value }
        let truncated = raw.components(separatedBy: " (").first ?? raw
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE MMM dd yyyy HH:mm:ss 'GMT'Z", "EEE, dd MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: truncated) {
                return Int64((date.timeIntervalSince1970 * 1000).rounded())
            }
        }
        return nil
    }

    private func parseISODateString(_ raw: String) -> Int64? {
        let chars = Array(raw)
        func digits(_ start: Int, _ count: Int) -> Int? {
            guard start + count <= chars.count else { return nil }
            var value = 0
            for offset in 0..<count {
                let ch = chars[start + offset]
                guard ch.isASCII, let digit = ch.wholeNumberValue, ch.isNumber else { return nil }
                value = value * 10 + digit
            }
            return value
        }
        guard chars.count >= 10,
              let year = digits(0, 4), chars[4] == "-",
              let month = digits(5, 2), chars[7] == "-",
              let day = digits(8, 2) else { return nil }
        var index = 10
        var hour = 0, minute = 0, second = 0, millisecond = 0
        var hasTime = false
        var offsetSeconds: Int? = nil
        if index < chars.count {
            guard chars[index] == "T" || chars[index] == "t" || chars[index] == " " else { return nil }
            index += 1
            guard let parsedHour = digits(index, 2) else { return nil }
            hour = parsedHour
            index += 2
            hasTime = true
            if index < chars.count, chars[index] == ":" {
                index += 1
                guard let parsedMinute = digits(index, 2) else { return nil }
                minute = parsedMinute
                index += 2
            }
            if index < chars.count, chars[index] == ":" {
                index += 1
                guard let parsedSecond = digits(index, 2) else { return nil }
                second = parsedSecond
                index += 2
            }
            if index < chars.count, chars[index] == "." || chars[index] == "," {
                index += 1
                var fraction = ""
                while index < chars.count, chars[index].isNumber {
                    fraction.append(chars[index])
                    index += 1
                }
                guard !fraction.isEmpty else { return nil }
                let padded = fraction + "000"
                millisecond = Int(padded.prefix(3)) ?? 0
            }
            if index < chars.count {
                if chars[index] == "Z" || chars[index] == "z" {
                    offsetSeconds = 0
                    index += 1
                } else if chars[index] == "+" || chars[index] == "-" {
                    let sign = chars[index] == "-" ? -1 : 1
                    index += 1
                    guard let offsetHour = digits(index, 2) else { return nil }
                    index += 2
                    var offsetMinute = 0
                    if index < chars.count, chars[index] == ":" {
                        index += 1
                        guard let parsed = digits(index, 2) else { return nil }
                        offsetMinute = parsed
                        index += 2
                    } else if index + 1 < chars.count, chars[index].isNumber, chars[index + 1].isNumber {
                        guard let parsed = digits(index, 2) else { return nil }
                        offsetMinute = parsed
                        index += 2
                    }
                    guard offsetHour <= 23, offsetMinute <= 59 else { return nil }
                    offsetSeconds = sign * (offsetHour * 3600 + offsetMinute * 60)
                } else {
                    return nil
                }
            }
        }
        guard index == chars.count else { return nil }
        guard (1...12).contains(month), day >= 1, day <= daysInMonth(year: year, month: month),
              hour <= 23, minute <= 59, second <= 59 else { return nil }
        let days = daysFromCivil(year: year, month: month, day: day)
        var epochMillis = ((days * 86400 + Int64(hour * 3600 + minute * 60 + second)) * 1000) + Int64(millisecond)
        if let offsetSeconds {
            epochMillis -= Int64(offsetSeconds) * 1000
        } else if hasTime {
            let approx = Date(timeIntervalSince1970: Double(epochMillis) / 1000)
            let offset = TimeZone.current.secondsFromGMT(for: approx)
            epochMillis -= Int64(offset) * 1000
            let adjusted = Date(timeIntervalSince1970: Double(epochMillis) / 1000)
            let secondOffset = TimeZone.current.secondsFromGMT(for: adjusted)
            if secondOffset != offset {
                epochMillis += Int64(offset - secondOffset) * 1000
            }
        }
        return epochMillis
    }

    private func parseURLOrThrow(_ raw: String, input: ToolInput, prefix: String) throws -> ParsedToolURL {
        do {
            return try parseToolURL(raw)
        } catch {
            throw invalid(input, "\(prefix): Invalid URL")
        }
    }

    private func runURLFamily(_ input: ToolInput) throws -> ToolOutput {
        let mode = input.options.string("mode", default: "")
        let effective: String
        if ["url-parser", "url-cleaner", "utm-cleaner", "query-string-builder", "query-string-parser", "utm-builder"].contains(mode) {
            effective = mode
        } else if mode == "parse" {
            effective = "url-parser"
        } else if mode == "clean" {
            effective = "url-cleaner"
        } else if mode == "encode", slug == "url-parser" || slug == "url-cleaner" {
            let text = try webText(input)
            return .text(percentEncodeComponent(text))
        } else if mode == "decode", slug == "url-parser" || slug == "url-cleaner" {
            let text = try webText(input)
            return .text(try percentDecodeComponentStrict(text, input: input))
        } else {
            effective = slug
        }

        switch effective {
        case "url-parser":
            let raw = try webText(input)
            let url = try parseURLOrThrow(raw, input: input, prefix: "Invalid URL")
            let passwordField = url.password.isEmpty ? "" : "***"
            let fields: [(String, String)] = [
                ("href", url.href),
                ("protocol", url.scheme + ":"),
                ("hostname", url.host),
                ("host", url.hostField),
                ("port", url.port),
                ("pathname", url.path),
                ("search", url.searchField),
                ("hash", url.hashField),
                ("username", url.username),
                ("password", passwordField),
                ("params", url.paramsObjectJSON()),
            ]
            return .text(fields.map { "\($0.0): \($0.1)" }.joined(separator: "\n"))
        case "url-cleaner", "utm-cleaner":
            let raw = try webText(input)
            var url = try parseURLOrThrow(raw, input: input, prefix: "Invalid URL")
            let pairs = url.pairs
            var removedKeys: [String] = []
            var kept: [(String, String)] = []
            for (key, value) in pairs {
                let drop = effective == "utm-cleaner" ? key.lowercased().hasPrefix("utm_") : isTrackingKey(key)
                if drop {
                    removedKeys.append(key)
                } else {
                    kept.append((key, value))
                }
            }
            if !removedKeys.isEmpty {
                url.setPairs(kept)
            }
            let text = url.href
            return ToolOutput(
                text: text,
                preview: PreviewPayload.text(text),
                metadata: ["removed": .number(Double(removedKeys.count))]
            )
        case "query-string-builder":
            return .text(try buildQueryString(input))
        case "query-string-parser":
            let raw = try webText(input)
            let query: String
            if let question = raw.firstIndex(of: "?") {
                query = String(raw[raw.index(after: question)...])
            } else {
                query = raw
            }
            let pairs = parseFormPairs(query)
            let text = pairs.map { "\($0.0)=\($0.1)" }.joined(separator: "\n")
            return ToolOutput(
                text: text,
                preview: PreviewPayload.text(text),
                metadata: ["parameters": .number(Double(pairs.count))]
            )
        case "utm-builder":
            return .text(try buildUTM(input))
        default:
            throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    private func percentEncodeComponent(_ text: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()".utf8)
        let digits = Array("0123456789ABCDEF".utf8)
        var result: [UInt8] = []
        for byte in text.utf8 {
            if allowed.contains(byte) {
                result.append(byte)
            } else {
                result += [37, digits[Int(byte >> 4)], digits[Int(byte & 15)]]
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private func percentDecodeComponentStrict(_ text: String, input: ToolInput) throws -> String {
        let bytes = Array(text.utf8)
        var output: [UInt8] = []
        var index = 0
        while index < bytes.count {
            guard bytes[index] == 37 else {
                output.append(bytes[index]); index += 1; continue
            }
            guard index + 2 < bytes.count, isHexDigitByte(bytes[index + 1]), isHexDigitByte(bytes[index + 2]) else {
                throw invalid(input, "Invalid percent-encoding: URI malformed")
            }
            output.append(hexNibbleValue(bytes[index + 1]) * 16 + hexNibbleValue(bytes[index + 2]))
            index += 3
        }
        guard let decoded = String(bytes: output, encoding: .utf8) else {
            throw invalid(input, "Invalid percent-encoding: URI malformed")
        }
        return decoded
    }

    private func buildQueryString(_ input: ToolInput) throws -> String {
        if let text = input.text { try checkLimit(input, text) }
        var pairs: [(String, String)] = []
        var supplied = false
        if let paramValue = input.options.values["params"] {
            supplied = true
            if case .list(let items) = paramValue {
                for item in items {
                    if let eq = item.firstIndex(of: "="), item.distance(from: item.startIndex, to: eq) > 0 {
                        pairs.append((String(item[..<eq]).trimmingCharacters(in: LocalTool.jsWhitespace),
                                      String(item[item.index(after: eq)...]).trimmingCharacters(in: LocalTool.jsWhitespace)))
                    }
                }
            } else if let raw = paramValue.stringValue {
                pairs.append(contentsOf: queryLines(raw))
            }
        }
        if !supplied, let raw = input.text {
            supplied = true
            pairs.append(contentsOf: queryLines(raw))
        }
        guard supplied else {
            throw invalid(input, "Supply query parameters as a key/value object.")
        }
        let query = serializeFormPairs(pairs)
        let encoded = input.options.string("spaceEncoding", default: "+") == "%20"
            ? query.replacingOccurrences(of: "+", with: "%20")
            : query
        return encoded.isEmpty ? "" : "?" + encoded
    }

    private func queryLines(_ raw: String) -> [(String, String)] {
        var pairs: [(String, String)] = []
        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmedLine = line.hasSuffix("\r") ? String(line.dropLast()) : String(line)
            if let eq = trimmedLine.firstIndex(of: "="), trimmedLine.distance(from: trimmedLine.startIndex, to: eq) > 0 {
                pairs.append((String(trimmedLine[..<eq]).trimmingCharacters(in: LocalTool.jsWhitespace),
                              String(trimmedLine[trimmedLine.index(after: eq)...]).trimmingCharacters(in: LocalTool.jsWhitespace)))
            }
        }
        return pairs
    }

    private func buildUTM(_ input: ToolInput) throws -> String {
        if let text = input.text { try checkLimit(input, text) }
        var fields: [String: String] = [:]
        for line in (input.text ?? "").split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmedLine = line.hasSuffix("\r") ? String(line.dropLast()) : String(line)
            if let eq = trimmedLine.firstIndex(of: "="), trimmedLine.distance(from: trimmedLine.startIndex, to: eq) > 0 {
                fields[String(trimmedLine[..<eq]).trimmingCharacters(in: LocalTool.jsWhitespace)] =
                    String(trimmedLine[trimmedLine.index(after: eq)...]).trimmingCharacters(in: LocalTool.jsWhitespace)
            }
        }
        func pick(_ key: String) -> String {
            if let value = input.options.values[key]?.stringValue { return value }
            return fields[key] ?? ""
        }
        let lowercase = input.options.bool("lowercase")
        func value(_ key: String) -> String {
            let picked = pick(key)
            return lowercase ? picked.lowercased(with: Locale(identifier: "en_US_POSIX")) : picked
        }
        let base = pick("url")
        guard !base.isEmpty else {
            throw invalid(input, "A base URL is required.")
        }
        var url = try parseURLOrThrow(base, input: input, prefix: "Invalid base URL")
        var pairs = url.pairs
        func setPair(_ key: String, _ newValue: String) {
            if let first = pairs.firstIndex(where: { $0.0 == key }) {
                pairs[first] = (key, newValue)
                var keptFirst = false
                pairs = pairs.filter { pair in
                    if pair.0 != key { return true }
                    if keptFirst { return false }
                    keptFirst = true
                    return true
                }
            } else {
                pairs.append((key, newValue))
            }
        }
        setPair("utm_source", value("source"))
        setPair("utm_medium", value("medium"))
        setPair("utm_campaign", value("campaign"))
        let term = value("term")
        if !term.isEmpty { setPair("utm_term", term) }
        let content = value("content")
        if !content.isEmpty { setPair("utm_content", content) }
        url.setPairs(pairs)
        return url.href
    }
}

public enum EncodingPackage {
    public static func engines() -> [String: any ToolEngine] {
        let slugs = [
            "base64", "base64-decode",
            "ascii-converter", "ascii-table", "base32-encoder", "binary-converter",
            "code-point-converter", "hex-decoder", "hex-encoder", "morse-code",
            "octal-converter", "rot13", "unicode-converter", "unicode-inspector",
            "html-decode", "html-entities",
            "http-headers-reference", "http-status", "mime-lookup",
            "number-base-converter",
            "timestamp-converter", "unix-timestamp",
            "query-string-builder", "query-string-parser", "url-cleaner", "url-decoder",
            "url-encoder", "url-parser", "utm-builder", "utm-cleaner",
        ]
        var engines: [String: any ToolEngine] = [:]
        for slug in slugs {
            engines[slug] = EncodingEngine(slug: slug)
        }
        return engines
    }
}

/// Unsigned big integer in base 10 (little-endian digits), sized for the
/// number-base converter.
private struct BigBase10 {
    private(set) var digits: [UInt8]

    static var zero: BigBase10 { BigBase10(digits: [0]) }
    static var one: BigBase10 { BigBase10(digits: [1]) }

    var isZero: Bool { digits.allSatisfy { $0 == 0 } }

    mutating func multiplySmall(_ factor: Int) {
        if isZero || factor == 1 { return }
        if factor == 0 { digits = [0]; return }
        var carry = 0
        for index in digits.indices {
            let product = Int(digits[index]) * factor + carry
            digits[index] = UInt8(product % 10)
            carry = product / 10
        }
        while carry > 0 {
            digits.append(UInt8(carry % 10))
            carry /= 10
        }
    }

    mutating func addSmall(_ value: Int) {
        var carry = value
        var index = 0
        while carry > 0 {
            if index == digits.count { digits.append(0) }
            let sum = Int(digits[index]) + carry
            digits[index] = UInt8(sum % 10)
            carry = sum / 10
            index += 1
        }
    }

    func compare(_ other: BigBase10) -> Int {
        if digits.count != other.digits.count { return digits.count < other.digits.count ? -1 : 1 }
        var index = digits.count - 1
        while index >= 0 {
            if digits[index] != other.digits[index] {
                return digits[index] < other.digits[index] ? -1 : 1
            }
            index -= 1
        }
        return 0
    }

    mutating func subtract(_ other: BigBase10) {
        var borrow = 0
        for index in digits.indices {
            let subtrahend = index < other.digits.count ? Int(other.digits[index]) : 0
            var value = Int(digits[index]) - subtrahend - borrow
            if value < 0 { value += 10; borrow = 1 } else { borrow = 0 }
            digits[index] = UInt8(value)
        }
        while digits.count > 1, digits.last == 0 { digits.removeLast() }
    }

    func divmodSmall(_ divisor: Int) -> (BigBase10, Int) {
        var quotient = [UInt8](repeating: 0, count: digits.count)
        var remainder = 0
        var index = digits.count - 1
        while index >= 0 {
            let current = remainder * 10 + Int(digits[index])
            quotient[index] = UInt8(current / divisor)
            remainder = current % divisor
            index -= 1
        }
        while quotient.count > 1, quotient.last == 0 { quotient.removeLast() }
        return (BigBase10(digits: quotient), remainder)
    }
}
