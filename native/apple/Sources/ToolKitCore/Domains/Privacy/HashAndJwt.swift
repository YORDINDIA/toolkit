import Foundation
import CryptoKit

enum HashSupport {
    static let algorithms = ["SHA-1", "SHA-256", "SHA-384", "SHA-512"]

    static func normalize(_ raw: String) -> String? {
        let a = raw.uppercased()
        switch a {
        case "SHA-1", "SHA1": return "SHA-1"
        case "SHA-256", "SHA256": return "SHA-256"
        case "SHA-384", "SHA384": return "SHA-384"
        case "SHA-512", "SHA512": return "SHA-512"
            default: return nil
        }
    }

    /// Hashes in 1 MB slices so large in-memory file data is processed incrementally.
    static func hash(_ data: Data, algorithm: String) -> String {
        let slices = stride(from: 0, to: max(data.count, 1), by: 1_048_576).map {
            data[$0..<min($0 + 1_048_576, data.count)]
        }
        switch algorithm {
        case "SHA-256":
            var h = SHA256()
            for s in slices { h.update(data: s) }
            return Data(Array(h.finalize())).privacyHex
        case "SHA-384":
            var h = SHA384()
            for s in slices { h.update(data: s) }
            return Data(Array(h.finalize())).privacyHex
        case "SHA-512":
            var h = SHA512()
            for s in slices { h.update(data: s) }
            return Data(Array(h.finalize())).privacyHex
        default:
            var h = Insecure.SHA1()
            for s in slices { h.update(data: s) }
            return Data(Array(h.finalize())).privacyHex
        }
    }

    static func hmac(_ data: Data, key: Data, algorithm: String) -> String {
        let sym = SymmetricKey(data: key)
        let message = Data(data)
        switch algorithm {
        case "SHA-256": return Data(Array(HMAC<SHA256>.authenticationCode(for: message, using: sym))).privacyHex
        case "SHA-384": return Data(Array(HMAC<SHA384>.authenticationCode(for: message, using: sym))).privacyHex
        case "SHA-512": return Data(Array(HMAC<SHA512>.authenticationCode(for: message, using: sym))).privacyHex
        default: return Data(Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: sym))).privacyHex
        }
    }

    static func hmacData(_ data: Data, key: Data, algorithm alg: String) -> Data {
        let sym = SymmetricKey(data: key)
        let message = Data(data)
        switch alg {
        case "HS256": return Data(HMAC<SHA256>.authenticationCode(for: message, using: sym))
        case "HS384": return Data(HMAC<SHA384>.authenticationCode(for: message, using: sym))
        case "HS512": return Data(HMAC<SHA512>.authenticationCode(for: message, using: sym))
        default: return Data()
        }
    }
}

public struct HashGeneratorEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        let requestedAlg = input.options.string("algorithm", default: "SHA-256")
        guard let algorithm = HashSupport.normalize(requestedAlg) else {
            throw EngineError.invalidInput(slug: slug, message: "Unsupported hash algorithm: \(requestedAlg).")
        }
        let secret = input.options.string("secret")
        let isFile = input.slug == "file-hash" || input.options.string("source") == "file"
        var rows: [(name: String, algorithm: String, value: String)] = []

        if isFile {
            guard !input.files.isEmpty else {
                throw EngineError.invalidInput(slug: slug, message: "Choose a file to hash.")
            }
            for (i, file) in input.files.enumerated() {
                try PrivacyLimits.check(file, slug: slug)
                if progress.isCancelled { throw EngineError.cancelled }
                let value = secret.isEmpty
                    ? HashSupport.hash(file.data, algorithm: algorithm)
                    : HashSupport.hmac(file.data, key: Data(secret.utf8), algorithm: algorithm)
                rows.append((file.name, secret.isEmpty ? algorithm : "HMAC-\(algorithm)", value))
                await progress.report(Double(i + 1) / Double(input.files.count), file.name)
            }
        } else {
            let text = input.text ?? ""
            guard !text.isEmpty else {
                throw EngineError.invalidInput(slug: slug, message: "Type some text to hash.")
            }
            let listed = input.options.list("algorithms")
            let selected = listed.isEmpty ? [algorithm] : listed.compactMap { HashSupport.normalize($0) }
            guard !selected.isEmpty else {
                throw EngineError.invalidInput(slug: slug, message: "Choose at least one hash algorithm.")
            }
            let bytes = Data(text.utf8)
            for alg in selected {
                if progress.isCancelled { throw EngineError.cancelled }
                let value = secret.isEmpty
                    ? HashSupport.hash(bytes, algorithm: alg)
                    : HashSupport.hmac(bytes, key: Data(secret.utf8), algorithm: alg)
                rows.append(("text", secret.isEmpty ? alg : "HMAC-\(alg)", value))
            }
        }
        let text = rows.map { "\($0.algorithm) (\($0.name)): \($0.value)" }.joined(separator: "\n")
        return ToolOutput(
            text: text,
            preview: .text(text),
            metadata: [
                "count": .number(Double(rows.count)),
                "algorithm": .string(algorithm),
                "source": .string(isFile ? "file" : "text"),
            ]
        )
    }
}

enum JwtSupport {
    struct Decoded {
        let header: [String: Any]
        let payload: [String: Any]
        let signature: String
        let signingInput: String
    }

    static func decode(_ token: String, slug: String) throws -> Decoded {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            throw EngineError.invalidInput(slug: slug, message: "A JWT must have three base64url segments.")
        }
        func json(_ segment: Substring) throws -> [String: Any] {
            guard let data = Data.decodedBase64(String(segment)),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let dict = obj as? [String: Any] else {
                throw EngineError.invalidInput(slug: slug, message: "The JWT segments are not valid base64url JSON.")
            }
            return dict
        }
        return Decoded(header: try json(parts[0]), payload: try json(parts[1]),
                       signature: String(parts[2]), signingInput: "\(parts[0]).\(parts[1])")
    }

    /// Returns true/false for HMAC algs; throws EngineError.invalidInput with the web message otherwise.
    static func verify(_ token: String, secret: String, slug: String) throws -> Bool {
        let decoded = try decode(token, slug: slug)
        let alg = (decoded.header["alg"] as? String) ?? ""
        guard ["HS256", "HS384", "HS512"].contains(alg) else {
            throw EngineError.invalidInput(slug: slug,
                message: "Only HMAC JWTs (HS256/HS384/HS512) are verified here. Received \(alg.isEmpty ? "no alg" : alg).")
        }
        let expected = Data.base64URL(HashSupport.hmacData(Data(decoded.signingInput.utf8), key: Data(secret.utf8), algorithm: alg))
        return constantTimeEqual(expected, decoded.signature)
    }

    static func sign(payloadJSON: String, secret: String, algorithm: String, slug: String) throws -> String {
        guard ["HS256", "HS384", "HS512"].contains(algorithm) else {
            throw EngineError.invalidInput(slug: slug, message: "Unsupported HMAC algorithm: \(algorithm).")
        }
        guard let payloadData = payloadJSON.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: payloadData)) != nil else {
            throw EngineError.invalidInput(slug: slug, message: "The payload must be valid JSON.")
        }
        // Re-serialize compactly like web JSON.stringify of the parsed value.
        let payloadObj = try! JSONSerialization.jsonObject(with: payloadData)
        let compact = try! JSONSerialization.data(withJSONObject: payloadObj, options: [.sortedKeys])
        let headerJSON = "{\"alg\":\"\(algorithm)\",\"typ\":\"JWT\"}"
        let input = "\(Data.base64URL(Data(headerJSON.utf8))).\(Data.base64URL(compact))"
        let sig = HashSupport.hmacData(Data(input.utf8), key: Data(secret.utf8), algorithm: algorithm)
        return "\(input).\(Data.base64URL(sig))"
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in ab.indices { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    static func prettyJSON(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys, .prettyPrinted]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

public struct JwtEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        let mode = input.options.string("mode", default: slug == "jwt-generator" ? "generator" : (slug == "jwt-inspect" ? "inspect" : "decode"))
        if progress.isCancelled { throw EngineError.cancelled }

        if mode == "generator" {
            let payload = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let secret = input.options.string("secret")
            guard !secret.isEmpty else {
                throw EngineError.invalidInput(slug: slug, message: "Enter a signing secret.")
            }
            let alg = input.options.string("algorithm", default: "HS256")
            let signed = try JwtSupport.sign(payloadJSON: payload.isEmpty ? "{}" : payload, secret: secret, algorithm: alg, slug: slug)
            return ToolOutput(
                text: signed,
                preview: .text(signed),
                metadata: ["algorithm": .string(alg), "characters": .number(Double(signed.count))],
                notice: "Signed locally with HMAC. No key leaves the browser."
            )
        }

        let token = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Paste a JWT first.")
        }
        let decoded = try JwtSupport.decode(token, slug: slug)
        let alg = (decoded.header["alg"] as? String) ?? "none"
        func num(_ key: String) -> Double? { (decoded.payload[key] as? NSNumber)?.doubleValue }
        let exp = num("exp"), iat = num("iat"), nbf = num("nbf")
        let now = Date().timeIntervalSince1970
        let status = exp == nil ? "no expiry claim" : (exp! < now ? "expired" : "valid time window")

        var verified = "not checked"
        let secret = input.options.string("secret")
        if !secret.isEmpty, mode == "inspect" {
            do {
                verified = try JwtSupport.verify(token, secret: secret, slug: slug) ? "true" : "false"
            } catch let error as EngineError {
                verified = error.errorDescription ?? "verification failed"
            }
        }
        let expiresText: String = {
            guard let exp else { return "-" }
            let fmt = ISO8601DateFormatter()
            return fmt.string(from: Date(timeIntervalSince1970: exp))
        }()
        let summary = """
        Algorithm: \(alg)
        Status: \(status)
        Issuer: \((decoded.payload["iss"] as? String) ?? "-")
        Subject: \((decoded.payload["sub"] as? String) ?? "-")
        Expires: \(expiresText)
        Signature: \(verified)
        """
        let detail = summary
            + "\n\nHeader:\n" + JwtSupport.prettyJSON(decoded.header)
            + "\n\nPayload:\n" + JwtSupport.prettyJSON(decoded.payload)
        return ToolOutput(
            text: detail,
            preview: .text(detail),
            metadata: [
                "algorithm": .string((decoded.header["alg"] as? String) ?? "unknown"),
                "status": .string(status),
            ],
            notice: mode == "inspect" && secret.isEmpty
                ? "Enter the HMAC secret to verify the signature. RS/PS/ES/EdDSA signatures are decoded but not verified here."
                : nil
        )
    }
}
