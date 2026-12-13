import Foundation

// WHATWG-flavoured URL parsing/serialization matching the web tools'
// `new URL(...)` and `URLSearchParams` behaviour for common absolute URLs.

enum URLEncodeSet {
    case path, query, specialQuery, fragment, userinfo, opaquePath
}

func percentEncodeURL(_ raw: String, set: URLEncodeSet) -> String {
    var mustEncode = [Bool](repeating: false, count: 256)
    func mark(_ byte: UInt8) { mustEncode[Int(byte)] = true }
    for byte in 0...0x1F { mark(UInt8(byte)) }
    mark(0x7F)
    mark(0x20); mark(34) // "
    mark(0x23) // #
    mark(0x3C); mark(0x3E) // < >
    switch set {
    case .path:
        mark(0x3F); mark(0x60); mark(0x7B); mark(0x7D); mark(0x5E) // ? ` { } ^
    case .query:
        break
    case .specialQuery:
        mark(0x27) // '
    case .fragment:
        mark(0x60)
    case .userinfo:
        for byte in [0x3F, 0x60, 0x7B, 0x7D, 0x5E, 0x2F, 0x3A, 0x3B, 0x3D, 0x40, 0x5B, 0x5C, 0x5D, 0x7C] as [UInt8] { mark(byte) }
    case .opaquePath:
        mark(0x60)
    }
    let hexDigits = Array("0123456789ABCDEF".utf8)
    let bytes = Array(raw.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(bytes.count)
    func hexValue(_ b: UInt8) -> Bool {
        (48...57).contains(b) || (65...70).contains(b) || (97...102).contains(b)
    }
    var i = 0
    while i < bytes.count {
        let byte = bytes[i]
        if byte == 37, i + 2 < bytes.count, hexValue(bytes[i + 1]), hexValue(bytes[i + 2]) {
            out.append(contentsOf: bytes[i...(i + 2)])
            i += 3
            continue
        }
        if byte >= 0x7F || mustEncode[Int(byte)] {
            out += [37, hexDigits[Int(byte >> 4)], hexDigits[Int(byte & 15)]]
        } else {
            out.append(byte)
        }
        i += 1
    }
    return String(decoding: out, as: UTF8.self)
}

func isHexDigitByte(_ b: UInt8) -> Bool {
    (48...57).contains(b) || (65...70).contains(b) || (97...102).contains(b)
}

func hexNibbleValue(_ b: UInt8) -> UInt8 {
    switch b {
    case 48...57: return b - 48
    case 65...70: return b - 55
    default: return b - 87
    }
}

/// Lenient URLSearchParams component decoding: `+` is space, valid `%XX`
/// bytes are decoded as UTF-8 with replacement, anything else is literal.
func decodeFormComponent(_ raw: String) -> String {
    let bytes = Array(raw.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(bytes.count)
    var i = 0
    while i < bytes.count {
        let byte = bytes[i]
        if byte == 43 {
            out.append(0x20)
            i += 1
        } else if byte == 37, i + 2 < bytes.count, isHexDigitByte(bytes[i + 1]), isHexDigitByte(bytes[i + 2]) {
            out.append(hexNibbleValue(bytes[i + 1]) * 16 + hexNibbleValue(bytes[i + 2]))
            i += 3
        } else {
            out.append(byte)
            i += 1
        }
    }
    return String(decoding: out, as: UTF8.self)
}

/// application/x-www-form-urlencoded serialization (URLSearchParams).
func encodeFormComponent(_ raw: String) -> String {
    let hexDigits = Array("0123456789ABCDEF".utf8)
    var out: [UInt8] = []
    for byte in raw.utf8 {
        if (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
            || byte == 42 || byte == 45 || byte == 46 || byte == 95 {
            out.append(byte)
        } else if byte == 0x20 {
            out.append(43)
        } else {
            out += [37, hexDigits[Int(byte >> 4)], hexDigits[Int(byte & 15)]]
        }
    }
    return String(decoding: out, as: UTF8.self)
}

func parseFormPairs(_ query: String) -> [(String, String)] {
    var pairs: [(String, String)] = []
    for piece in query.split(separator: "&", omittingEmptySubsequences: false) where !piece.isEmpty {
        let piece = String(piece)
        if let eq = piece.firstIndex(of: "=") {
            pairs.append((decodeFormComponent(String(piece[..<eq])),
                          decodeFormComponent(String(piece[piece.index(after: eq)...]))))
        } else {
            pairs.append((decodeFormComponent(piece), ""))
        }
    }
    return pairs
}

func serializeFormPairs(_ pairs: [(String, String)]) -> String {
    pairs.map { "\(encodeFormComponent($0.0))=\(encodeFormComponent($0.1))" }.joined(separator: "&")
}

func jsonString(_ value: String) -> String {
    var out = "\""
    for scalar in value.unicodeScalars {
        switch scalar.value {
        case 34: out += "\\\""
        case 92: out += "\\\\"
        case 8: out += "\\b"
        case 12: out += "\\f"
        case 10: out += "\\n"
        case 13: out += "\\r"
        case 9: out += "\\t"
        case 0...31:
            let hex = String(scalar.value, radix: 16)
            out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        default:
            out.append(Character(scalar))
        }
    }
    return out + "\""
}

struct ParsedToolURL {
    var scheme: String = ""
    var username: String = ""
    var password: String = ""
    var passwordPresent = false
    var host: String = ""
    var port: String = ""
    var path: String = ""
    var query: String = ""
    var queryPresent = false
    var fragment: String = ""
    var fragmentPresent = false
    var hasAuthority = false

    var href: String {
        var result = scheme + ":"
        if hasAuthority {
            result += "//"
            if !username.isEmpty || !password.isEmpty {
                result += username
                if passwordPresent { result += ":" + password }
                result += "@"
            }
            result += host
            if !port.isEmpty { result += ":" + port }
        }
        result += path
        if queryPresent { result += "?" + query }
        if fragmentPresent { result += "#" + fragment }
        return result
    }

    var searchField: String { query.isEmpty ? "" : "?" + query }
    var hashField: String { fragment.isEmpty ? "" : "#" + fragment }
    var hostField: String {
        if !port.isEmpty { return host + ":" + port }
        return host
    }

    var pairs: [(String, String)] { parseFormPairs(query) }

    mutating func setPairs(_ newPairs: [(String, String)]) {
        query = serializeFormPairs(newPairs)
        queryPresent = !query.isEmpty
    }

    func paramsObjectJSON() -> String {
        var order: [String] = []
        var values: [String: String] = [:]
        for (key, value) in pairs {
            if values[key] == nil { order.append(key) }
            values[key] = value
        }
        return "{" + order.map { "\(jsonString($0)):\(jsonString(values[$0]!))" }.joined(separator: ",") + "}"
    }
}

enum URLParseFailure: Error {
    case invalid
}

private func removeDotSegments(path: String) -> String {
    func isSingleDot(_ segment: String) -> Bool {
        let lower = segment.lowercased()
        return lower == "." || lower == "%2e"
    }
    func isDoubleDot(_ segment: String) -> Bool {
        let lower = segment.lowercased()
        return lower == ".." || lower == ".%2e" || lower == "%2e." || lower == "%2e%2e"
    }
    let absolute = path.hasPrefix("/")
    var segments = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if absolute { segments.removeFirst() }
    var stack: [String] = []
    var trailingSlash = false
    for (index, segment) in segments.enumerated() {
        let last = index == segments.count - 1
        if isSingleDot(segment) {
            if last { trailingSlash = true }
        } else if isDoubleDot(segment) {
            if !stack.isEmpty { stack.removeLast() }
            if last { trailingSlash = true }
        } else {
            stack.append(segment)
        }
    }
    var result = (absolute ? "/" : "") + stack.joined(separator: "/")
    if trailingSlash, !result.hasSuffix("/") { result += "/" }
    if result.isEmpty, absolute { result = "/" }
    return result
}

func parseToolURL(_ input: String) throws -> ParsedToolURL {
    var bytes = Array(input.utf8).filter { $0 != 9 && $0 != 10 && $0 != 13 }
    while let first = bytes.first, first <= 0x20 { bytes.removeFirst() }
    while let last = bytes.last, last <= 0x20 { bytes.removeLast() }
    guard let first = bytes.first, (65...90).contains(first) || (97...122).contains(first) else {
        throw URLParseFailure.invalid
    }
    var schemeEnd = 1
    while schemeEnd < bytes.count {
        let b = bytes[schemeEnd]
        if (65...90).contains(b) || (97...122).contains(b) || (48...57).contains(b) || b == 43 || b == 45 || b == 46 {
            schemeEnd += 1
        } else { break }
    }
    guard schemeEnd < bytes.count, bytes[schemeEnd] == 58 else { throw URLParseFailure.invalid }
    let scheme = String(decoding: bytes[..<schemeEnd], as: UTF8.self).lowercased()
    var rest = Array(bytes[(schemeEnd + 1)...])
    let specialSchemes: Set<String> = ["http", "https", "ws", "wss", "ftp", "file"]
    let special = specialSchemes.contains(scheme)

    var url = ParsedToolURL()
    url.scheme = scheme

    func splitPathQueryFragment(_ inputRemainder: [UInt8]) -> (String, String?, String?) {
        var remainder = inputRemainder
        var pathEnd = remainder.count
        var query: String? = nil
        var fragment: String? = nil
        if let hash = remainder.firstIndex(of: 35) {
            fragment = String(decoding: remainder[(hash + 1)...], as: UTF8.self)
            pathEnd = hash
            remainder = Array(remainder[..<hash])
        }
        let body = Array(remainder[..<pathEnd])
        if let question = body.firstIndex(of: 63) {
            query = String(decoding: body[(question + 1)...], as: UTF8.self)
            return (String(decoding: body[..<question], as: UTF8.self), query, fragment)
        }
        return (String(decoding: body, as: UTF8.self), query, fragment)
    }

    func defaultPort(_ scheme: String) -> Int? {
        switch scheme {
        case "http", "ws": return 80
        case "https", "wss": return 443
        case "ftp": return 21
        default: return nil
        }
    }

    func parseAuthority(_ authority: [UInt8]) throws {
        var hostPort = authority
        if let at = authority.lastIndex(of: 64) {
            let userinfo = Array(authority[..<at])
            hostPort = Array(authority[(at + 1)...])
            url.hasAuthority = true
            if let colon = userinfo.firstIndex(of: 58) {
                url.username = percentEncodeURL(String(decoding: userinfo[..<colon], as: UTF8.self), set: .userinfo)
                url.password = percentEncodeURL(String(decoding: userinfo[(colon + 1)...], as: UTF8.self), set: .userinfo)
                url.passwordPresent = true
            } else {
                url.username = percentEncodeURL(String(decoding: userinfo, as: UTF8.self), set: .userinfo)
            }
        }
        var portString: String? = nil
        if hostPort.first == 91 {
            guard let close = hostPort.firstIndex(of: 93) else { throw URLParseFailure.invalid }
            let inside = String(decoding: hostPort[1..<close], as: UTF8.self).lowercased()
            url.host = "[" + inside + "]"
            let tail = Array(hostPort[(close + 1)...])
            if !tail.isEmpty {
                guard tail.first == 58 else { throw URLParseFailure.invalid }
                portString = String(decoding: tail[1...], as: UTF8.self)
            }
        } else if let colon = hostPort.firstIndex(of: 58) {
            url.host = String(decoding: hostPort[..<colon], as: UTF8.self).lowercased()
            portString = String(decoding: hostPort[(colon + 1)...], as: UTF8.self)
        } else {
            url.host = String(decoding: hostPort, as: UTF8.self).lowercased()
        }
        if let portString {
            if !portString.isEmpty {
                guard portString.utf8.allSatisfy({ (48...57).contains($0) }) else { throw URLParseFailure.invalid }
                var value = 0
                for digit in portString.utf8 {
                    value = value * 10 + Int(digit - 48)
                    if value > 65535 { throw URLParseFailure.invalid }
                }
                if value != defaultPort(scheme) { url.port = String(value) }
            }
        }
        if special, scheme != "file", url.host.isEmpty { throw URLParseFailure.invalid }
        if special, url.host.utf8.contains(where: { $0 <= 0x20 || $0 == 35 || $0 == 47 || $0 == 58 || $0 == 60 || $0 == 62 || $0 == 63 || $0 == 64 || $0 == 91 || $0 == 92 || $0 == 93 || $0 == 94 || $0 == 124 }) {
            throw URLParseFailure.invalid
        }
    }

    func finish(remainder: [UInt8], hierarchical: Bool) {
        let (rawPath, rawQuery, rawFragment) = splitPathQueryFragment(remainder)
        if hierarchical {
            if rawPath.isEmpty {
                url.path = special ? "/" : ""
            } else {
                url.path = percentEncodeURL(removeDotSegments(path: rawPath), set: .path)
            }
        } else {
            url.path = percentEncodeURL(rawPath, set: .opaquePath)
        }
        if let rawQuery {
            url.queryPresent = true
            url.query = percentEncodeURL(rawQuery, set: special ? .specialQuery : .query)
        }
        if let rawFragment {
            url.fragmentPresent = true
            url.fragment = percentEncodeURL(rawFragment, set: .fragment)
        }
    }

    if special, scheme != "file" {
        // WHATWG treats backslashes as slashes and the scheme slashes as optional.
        var cut = rest.count
        if let q = rest.firstIndex(of: 63) { cut = min(cut, q) }
        if let h = rest.firstIndex(of: 35) { cut = min(cut, h) }
        for i in 0..<cut where rest[i] == 92 { rest[i] = 47 }
        while rest.first == 47 { rest.removeFirst() }
        let authEnd = rest.firstIndex(where: { $0 == 47 || $0 == 63 || $0 == 35 }) ?? rest.count
        url.hasAuthority = true
        try parseAuthority(Array(rest[..<authEnd]))
        finish(remainder: Array(rest[authEnd...]), hierarchical: true)
    } else if rest.count >= 2, rest[0] == 47, rest[1] == 47 {
        url.hasAuthority = true
        let afterSlashes = Array(rest[2...])
        let authEnd = afterSlashes.firstIndex(where: { $0 == 47 || $0 == 63 || $0 == 35 }) ?? afterSlashes.count
        try parseAuthority(Array(afterSlashes[..<authEnd]))
        finish(remainder: Array(afterSlashes[authEnd...]), hierarchical: true)
    } else if special, scheme == "file" {
        url.hasAuthority = true
        if rest.first == 47 {
            finish(remainder: rest, hierarchical: true)
        } else {
            url.path = percentEncodeURL(String(decoding: rest, as: UTF8.self), set: .opaquePath)
            let (_, rawQuery, rawFragment) = splitPathQueryFragment(rest)
            if let rawQuery { url.queryPresent = true; url.query = percentEncodeURL(rawQuery, set: .specialQuery) }
            if let rawFragment { url.fragmentPresent = true; url.fragment = percentEncodeURL(rawFragment, set: .fragment) }
        }
    } else {
        let (rawPath, rawQuery, rawFragment) = splitPathQueryFragment(rest)
        url.path = percentEncodeURL(rawPath, set: .opaquePath)
        if let rawQuery { url.queryPresent = true; url.query = percentEncodeURL(rawQuery, set: .query) }
        if let rawFragment { url.fragmentPresent = true; url.fragment = percentEncodeURL(rawFragment, set: .fragment) }
    }
    return url
}
