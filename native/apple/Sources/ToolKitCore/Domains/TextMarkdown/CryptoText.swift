import CommonCrypto
import CryptoKit
import Foundation
import Security

enum TMCEngine {
    static let iterations = 250_000
    static let header = Array("YORD-ENC-v1\n".utf8)

    static func run(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let password = TM.sopt(input.options, "password", "")
        guard !password.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Enter a password.")
        }
        let mode = TM.sopt(input.options, "mode", slug == "decrypt-text" ? "decrypt" : "encrypt")
        let text = TM.jsTrim(input.text ?? "")
        guard !text.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Enter some text.")
        }
        try TM.checkSize(text, slug: slug)
        try TM.checkCancelled(progress)
        if mode == "decrypt" {
            return try decrypt(text: text, password: password, slug: slug, progress: progress)
        }
        return try encrypt(text: text, password: password, slug: slug, progress: progress)
    }

    static func encrypt(text: String, password: String, slug: String, progress: ProgressSink) throws -> ToolOutput {
        let salt = randomBytes(16)
        let iv = randomBytes(12)
        let packed = try webFormatCiphertext(plaintext: Array(text.utf8), password: password,
                                             salt: salt, iv: iv, slug: slug)
        try TM.checkCancelled(progress)
        let encoded = Data(packed).base64EncodedString()
        var out = ToolOutput(text: encoded)
        out.metadata = [
            "encrypted": .bool(true),
            "characters": .number(Double(TM.utf16Length(encoded))),
            "algorithm": .string("AES-256-GCM"),
        ]
        out.notice = "The Base64 output contains the salt, IV and PBKDF2 iteration count. The password is not stored."
        return out
    }

    static func decrypt(text: String, password: String, slug: String, progress: ProgressSink) throws -> ToolOutput {
        guard let data = forgivingBase64(text) else {
            throw EngineError.invalidInput(slug: slug, message: "The encrypted text is not valid Base64.")
        }
        let payload = try unpack(data, slug: slug)
        let key = try deriveKey(password: password, salt: payload.salt, slug: slug)
        try TM.checkCancelled(progress)
        let plain: [UInt8]
        do {
            plain = try aesGCMDecrypt(ciphertextWithTag: payload.ciphertext, key: key, iv: payload.iv)
        } catch {
            throw EngineError.invalidInput(slug: slug,
                message: "Wrong password or the encrypted file was modified.")
        }
        let decoded = String(decoding: plain, as: UTF8.self)
        var out = ToolOutput.text(decoded)
        out.metadata = [
            "decrypted": .bool(true),
            "characters": .number(Double(TM.utf16Length(decoded))),
        ]
        return out
    }

    // MARK: - web wire format (src/features/files/helpers/crypto.ts)

    static func webFormatCiphertext(plaintext: [UInt8], password: String,
                                    salt: [UInt8], iv: [UInt8], slug: String) throws -> [UInt8] {
        let key = try deriveKey(password: password, salt: salt, slug: slug)
        let nonce = try AES.GCM.Nonce(data: Data(iv))
        let sealed = try AES.GCM.seal(Data(plaintext), using: key, nonce: nonce)
        let ciphertext = [UInt8](sealed.ciphertext) + [UInt8](sealed.tag)
        return packEncrypted(name: "message.txt", type: "text/plain",
                             salt: salt, iv: iv, ciphertext: ciphertext)
    }

    static func packEncrypted(name: String, type: String,
                              salt: [UInt8], iv: [UInt8], ciphertext: [UInt8]) -> [UInt8] {
        let meta = "{\"v\":1,\"name\":\(TMJSON.escape(name)),\"type\":\(TMJSON.escape(type)),"
            + "\"kdf\":\"PBKDF2-SHA256\",\"iterations\":\(iterations),"
            + "\"salt\":\"\(Data(salt).base64EncodedString())\",\"iv\":\"\(Data(iv).base64EncodedString())\"}"
        let metaBytes = Array(meta.utf8)
        var out = header
        let length = UInt32(metaBytes.count)
        out += [UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF),
                UInt8((length >> 16) & 0xFF), UInt8((length >> 24) & 0xFF)]
        out += metaBytes
        out += ciphertext
        return out
    }

    struct Unpacked {
        var name: String
        var type: String
        var salt: [UInt8]
        var iv: [UInt8]
        var ciphertext: [UInt8]
    }

    static func unpack(_ data: [UInt8], slug: String) throws -> Unpacked {
        func corrupt() -> EngineError {
            EngineError.invalidInput(slug: slug, message: "The encrypted file header is corrupt.")
        }
        guard data.count >= header.count, Array(data[0..<header.count]) == header else {
            throw EngineError.invalidInput(slug: slug, message: "This is not a Yord encrypted file.")
        }
        guard data.count >= header.count + 4 else { throw corrupt() }
        let metaLen = Int(data[header.count])
            | Int(data[header.count + 1]) << 8
            | Int(data[header.count + 2]) << 16
            | Int(data[header.count + 3]) << 24
        let metaStart = header.count + 4
        guard metaLen >= 0, data.count >= metaStart + metaLen else { throw corrupt() }
        let metaData = Data(data[metaStart..<(metaStart + metaLen)])
        let parsed: Any
        do {
            parsed = try JSONSerialization.jsonObject(with: metaData)
        } catch {
            throw corrupt()
        }
        guard let meta = parsed as? [String: Any] else { throw corrupt() }
        let version = (meta["v"] as? NSNumber)?.intValue ?? -1
        guard version == 1, (meta["kdf"] as? String) == "PBKDF2-SHA256" else {
            throw EngineError.invalidInput(slug: slug, message: "Unsupported encrypted file format.")
        }
        guard let saltString = meta["salt"] as? String, let salt = forgivingBase64(saltString),
              let ivString = meta["iv"] as? String, let iv = forgivingBase64(ivString) else {
            throw corrupt()
        }
        return Unpacked(name: meta["name"] as? String ?? "decrypted.bin",
                        type: meta["type"] as? String ?? "application/octet-stream",
                        salt: salt, iv: iv,
                        ciphertext: Array(data[(metaStart + metaLen)...]))
    }

    // MARK: - primitives

    static func deriveKey(password: String, salt: [UInt8], slug: String) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let passwordBytes = Array(password.utf8CString.dropLast())
        let status: Int32 = passwordBytes.withUnsafeBufferPointer { passwordPointer in
            salt.withUnsafeBufferPointer { saltPointer in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     passwordPointer.baseAddress, passwordBytes.count,
                                     saltPointer.baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                     UInt32(iterations),
                                     &derived, derived.count)
            }
        }
        guard status == 0 else {
            throw EngineError.ioFailure(message: "Key derivation failed.")
        }
        _ = slug
        return SymmetricKey(data: derived)
    }

    static func aesGCMDecrypt(ciphertextWithTag: [UInt8], key: SymmetricKey, iv: [UInt8]) throws -> [UInt8] {
        guard ciphertextWithTag.count >= 16 else {
            throw CryptoKitError.incorrectParameterSize
        }
        let nonce = try AES.GCM.Nonce(data: Data(iv))
        let box = try AES.GCM.SealedBox(nonce: nonce,
                                        ciphertext: Data(ciphertextWithTag.dropLast(16)),
                                        tag: Data(ciphertextWithTag.suffix(16)))
        return [UInt8](try AES.GCM.open(box, using: key))
    }

    static func randomBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        if status != errSecSuccess {
            // Fall back to system random when the secure source is unavailable.
            bytes = (0..<count).map { _ in UInt8.random(in: 0...255) }
        }
        return bytes
    }

    /// WHATWG forgiving-base64 (atob): ASCII whitespace is stripped, missing
    /// padding is tolerated, a leftover single character is an error.
    static func forgivingBase64(_ s: String) -> [UInt8]? {
        var scalars = s.unicodeScalars.filter {
            $0.value != 0x20 && $0.value != 0x09 && $0.value != 0x0A && $0.value != 0x0C && $0.value != 0x0D
        }
        var padding = 0
        while let last = scalars.last, last.value == 0x3D, padding < 2 {
            scalars.removeLast(); padding += 1
        }
        for scalar in scalars {
            let v = scalar.value
            let ok = (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || v == 0x2B || v == 0x2F
            if !ok { return nil }
        }
        if scalars.count % 4 == 1 { return nil }
        var text = String(String.UnicodeScalarView(scalars))
        while text.count % 4 != 0 { text.append("=") }
        guard let data = Data(base64Encoded: text) else { return nil }
        return [UInt8](data)
    }
}
