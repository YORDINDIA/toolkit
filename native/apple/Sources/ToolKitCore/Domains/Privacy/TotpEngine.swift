import Foundation
import CommonCrypto

enum TotpSupport {
    static let base32Alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

    enum Failure: Error {
        case emptySecret
        case invalidCharacter(Character)
        case invalidURI
        var message: String {
            switch self {
            case .emptySecret: return "Enter a base32 secret."
            case .invalidCharacter(let c): return "Invalid Base32 character: \(c)."
            case .invalidURI: return "This is not a valid otpauth:// URI."
            }
        }
    }

    static func base32Decode(_ input: String) throws -> Data {
        var clean = input.uppercased().filter { !$0.isWhitespace && $0 != "=" && $0 != "-" }
        clean = clean.replacingOccurrences(of: "0", with: "O").replacingOccurrences(of: "1", with: "I")
        guard !clean.isEmpty else { throw Failure.emptySecret }
        var bits = ""
        bits.reserveCapacity(clean.count * 5)
        for ch in clean {
            guard let idx = base32Alphabet.firstIndex(of: ch) else { throw Failure.invalidCharacter(ch) }
            bits += String(base32Alphabet.distance(from: base32Alphabet.startIndex, to: idx), radix: 2).padLeft(to: 5)
        }
        var bytes: [UInt8] = []
        var index = bits.startIndex
        while let end = bits.index(index, offsetBy: 8, limitedBy: bits.endIndex) {
            bytes.append(UInt8(bits[index..<end], radix: 2) ?? 0)
            index = end
        }
        return Data(bytes)
    }

    static func normalizeAlgorithm(_ raw: String) -> String {
        let a = raw.uppercased().replacingOccurrences(of: "-", with: "")
        if a == "SHA256" { return "SHA-256" }
        if a == "SHA512" { return "SHA-512" }
        return "SHA-1"
    }

    private static func ccAlgorithm(_ algorithm: String) -> CCHmacAlgorithm {
        // CommonHMAC.h order: SHA1 = 0, MD5 = 1, SHA256 = 2, SHA384 = 3, SHA512 = 4, SHA224 = 5.
        switch normalizeAlgorithm(algorithm) {
        case "SHA-256": return CCHmacAlgorithm(2)
        case "SHA-512": return CCHmacAlgorithm(4)
        default: return CCHmacAlgorithm(0)
        }
    }

    private static func digestLength(_ algorithm: String) -> Int {
        switch normalizeAlgorithm(algorithm) {
        case "SHA-256": return 32
        case "SHA-512": return 64
        default: return 20
        }
    }

    /// RFC 4226 HOTP core. Also exposed under the `totp(secret:counter:digits:)` name for tests.
    static func hotp(secret: String, counter: UInt64, digits: Int = 6, algorithm: String = "SHA-1") throws -> String {
        let key = try base32Decode(secret)
        var message = Data(count: 8)
        for i in 0..<8 {
            message[i] = UInt8((counter >> UInt64(8 * (7 - i))) & 0xff)
        }
        var mac = Data(count: digestLength(algorithm))
        // CCHmac returns void; output length is fixed by the algorithm.
        mac.withUnsafeMutableBytes { macPtr in
            key.withUnsafeBytes { (keyPtr: UnsafeRawBufferPointer) in
                message.withUnsafeBytes { (msgPtr: UnsafeRawBufferPointer) in
                    CCHmac(ccAlgorithm(algorithm),
                           keyPtr.baseAddress, key.count,
                           msgPtr.baseAddress, message.count,
                           macPtr.baseAddress)
                }
            }
        }
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let binary = (UInt32(mac[offset] & 0x7f) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        let clampedDigits = max(1, min(10, digits))
        var modulus: UInt64 = 1
        for _ in 0..<clampedDigits { modulus *= 10 }
        let code = UInt64(binary) % modulus
        return String(code).padLeft(to: clampedDigits)
    }

    static func totp(secret: String, counter: UInt64, digits: Int = 6, algorithm: String = "SHA-1") throws -> String {
        try hotp(secret: secret, counter: counter, digits: digits, algorithm: algorithm)
    }

    static func totp(secret: String, atEpochSeconds: Double, period: Int = 30, digits: Int = 6, algorithm: String = "SHA-1") throws -> String {
        let counter = UInt64(max(0, atEpochSeconds) / Double(max(1, period)))
        return try hotp(secret: secret, counter: counter, digits: digits, algorithm: algorithm)
    }

    struct ParsedOtpauth {
        var type: String = "totp"
        var label: String = ""
        var secret: String = ""
        var issuer: String = ""
        var algorithm: String = "SHA-1"
        var digits: Int = 6
        var period: Int = 30
        var counter: UInt64 = 0
    }

    static func parseOtpauth(_ raw: String) throws -> ParsedOtpauth {
        guard let url = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "otpauth",
              let host = url.host?.lowercased(),
              host == "totp" || host == "hotp" else { throw Failure.invalidURI }
        var query: [String: String] = [:]
        for item in url.queryItems ?? [] { query[item.name] = item.value ?? "" }
        let label = (url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path)
            .removingPercentEncoding ?? url.path
        let secret = query["secret"] ?? ""
        guard !secret.isEmpty else { throw Failure.emptySecret }
        let digitsRaw = Int(query["digits"] ?? "") ?? 6
        var parsed = ParsedOtpauth()
        parsed.type = host
        parsed.label = label
        parsed.secret = secret
        parsed.issuer = query["issuer"] ?? label.split(separator: ":").first.map(String.init) ?? ""
        parsed.algorithm = normalizeAlgorithm(query["algorithm"] ?? "SHA-1")
        parsed.digits = [6, 7, 8].contains(digitsRaw) ? digitsRaw : 6
        parsed.period = max(1, Int(query["period"] ?? "") ?? 30)
        let counterRaw = query["counter"].flatMap { Int($0) } ?? 0
        parsed.counter = UInt64(max(0, counterRaw))
        return parsed
    }

    static func secondsRemaining(period: Int, atEpochSeconds: Double) -> Int {
        let p = max(1, period)
        return p - (Int(atEpochSeconds) % p)
    }
}

private extension String {
    func padLeft(to length: Int) -> String {
        guard count < length else { return self }
        return String(repeating: "0", count: length - count) + self
    }
}

public struct TotpEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        if progress.isCancelled { throw EngineError.cancelled }
        let rawText = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var secret = input.options.string("secret").trimmingCharacters(in: .whitespacesAndNewlines)
        var issuer = input.options.string("issuer", default: "Example")
        var label = input.options.string("label", default: "user@example.com")
        var digits = input.options.int("digits", default: 6)
        var period = input.options.int("period", default: 30)
        var algorithm = input.options.string("algorithm", default: "SHA-1")
        var counterOption = UInt64(max(0, input.options.int("counter", default: 0)))
        var mode = "totp"

        if rawText.lowercased().hasPrefix("otpauth://") {
            do {
                let parsed = try TotpSupport.parseOtpauth(rawText)
                secret = parsed.secret
                issuer = parsed.issuer
                label = parsed.label
                digits = parsed.digits
                period = parsed.period
                algorithm = parsed.algorithm
                mode = parsed.type
                counterOption = parsed.counter
            } catch let error as TotpSupport.Failure {
                throw EngineError.invalidInput(slug: slug, message: error.message)
            }
        }
        guard !secret.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Enter a base32 secret.")
        }
        algorithm = TotpSupport.normalizeAlgorithm(algorithm)
        period = max(1, period)
        if ![6, 7, 8].contains(digits) { digits = 6 }

        let atOption = input.options.double("at")
        let now = atOption != 0 ? atOption : Date().timeIntervalSince1970
        let code: String
        do {
            if mode == "hotp" {
                code = try TotpSupport.hotp(secret: secret, counter: counterOption, digits: digits, algorithm: algorithm)
            } else {
                code = try TotpSupport.totp(secret: secret, atEpochSeconds: now, period: period, digits: digits, algorithm: algorithm)
            }
        } catch let error as TotpSupport.Failure {
            throw EngineError.invalidInput(slug: slug, message: error.message)
        }
        let remaining = TotpSupport.secondsRemaining(period: period, atEpochSeconds: now)
        let text = """
        Code: \(code)
        Issuer: \(issuer)
        Account: \(label)
        Period: \(period)s
        Remaining: \(remaining)s
        """
        return ToolOutput(
            text: text,
            preview: .text(text),
            metadata: [
                "code": .string(code),
                "mode": .string(mode),
                "digits": .number(Double(digits)),
                "period": .number(Double(period)),
                "remaining": .number(Double(remaining)),
            ],
            notice: mode == "hotp" ? "HOTP is counter-based; the code changes only when the counter advances." : nil
        )
    }
}
