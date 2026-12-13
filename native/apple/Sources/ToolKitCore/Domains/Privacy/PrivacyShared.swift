import Foundation
import Security

/// 250 MB ceiling shared by every privacy engine that accepts file bytes.
enum PrivacyLimits {
    static let maxFileBytes = 250 * 1024 * 1024

    static func check(_ file: NamedBytes, slug: String) throws {
        if file.data.count > maxFileBytes {
            throw EngineError.tooLarge(slug: slug, message: "This file is larger than 250 MB.")
        }
    }

    static func firstFile(_ input: ToolInput, message: String = "Choose a file.") throws -> NamedBytes {
        guard let file = input.files.first else {
            throw EngineError.invalidInput(slug: input.slug, message: message)
        }
        try check(file, slug: input.slug)
        return file
    }
}

enum PrivacyRandom {
    static func bytes(_ count: Int) -> Data {
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { ptr in
            SecRandomCopyBytes(kSecRandomDefault, count, ptr.baseAddress!.assumingMemoryBound(to: UInt8.self))
        }
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed")
        return data
    }

    /// Uniform value in `0..<bound` via rejection sampling (no modulo bias).
    static func index(_ bound: Int) -> Int {
        precondition(bound > 0)
        if bound == 1 { return 0 }
        let limit = (256 / bound) * bound
        while true {
            let byte = bytes(1).withUnsafeBytes { $0.load(as: UInt8.self) }
            if Int(byte) < limit { return Int(byte) % bound }
        }
    }

    static func pickChars(length: Int, charset: String) -> String {
        var unique: [Character] = []
        var seen = Set<Character>()
        for ch in charset where !seen.contains(ch) {
            seen.insert(ch)
            unique.append(ch)
        }
        guard !unique.isEmpty else { return "" }
        if unique.count == 1 { return String(repeating: unique[0], count: length) }
        let limit = (256 / unique.count) * unique.count
        var out: [Character] = []
        out.reserveCapacity(length)
        while out.count < length {
            for byte in bytes(min(4096, (length - out.count) * 3)) {
                if Int(byte) >= limit { continue }
                out.append(unique[Int(byte) % unique.count])
                if out.count == length { break }
            }
        }
        return String(out)
    }
}

extension Data {
    var privacyHex: String {
        map { String(format: "%02x", $0) }.joined()
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Decodes base64 or unpadded base64url. Returns nil on invalid characters.
    static func decodedBase64(_ string: String) -> Data? {
        var s = string.filter { !$0.isWhitespace }
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 { s += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: s, options: [])
    }
}
