import Foundation
import CommonCrypto
import CryptoKit

/// Byte-compatible with the web YORD-ENC-v1 envelope (`src/features/files/helpers/crypto.ts`):
/// `"YORD-ENC-v1\n"` + LE uint32 meta length + JSON meta + AES-256-GCM ciphertext||tag.
enum FileEnvelope {
    static let header = Data("YORD-ENC-v1\n".utf8)
    static let iterations = 250_000
    static let maxIterations = 10_000_000

    enum Failure: Error {
        case emptyPassword
        case notYord
        case corruptHeader
        case unsupportedFormat
        case wrongPassword

        var message: String {
            switch self {
            case .emptyPassword: return "Enter a password."
            case .notYord: return "This is not a Yord encrypted file."
            case .corruptHeader: return "The encrypted file header is corrupt."
            case .unsupportedFormat: return "Unsupported encrypted file format."
            case .wrongPassword: return "Wrong password or the encrypted file was modified."
            }
        }
    }

    struct Unpacked {
        let name: String
        let type: String
        let salt: Data
        let iv: Data
        let iterations: Int
        let ciphertext: Data
    }

    static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let passwordData = Data(password.utf8)
        var derived = Data(count: 32)
        // CCKeyDerivationPBKDF: algorithm kCCPBKDF2 = 2, PRF kCCPRFHmacAlgSHA256 = 3 (CommonKeyDerivation.h).
        let status: Int32 = derived.withUnsafeMutableBytes { derivedPtr in
            passwordData.withUnsafeBytes { passwordPtr in
                salt.withUnsafeBytes { saltPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(2),
                        passwordPtr.baseAddress!.assumingMemoryBound(to: CChar.self),
                        passwordData.count,
                        saltPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        salt.count,
                        CCPseudoRandomAlgorithm(3),
                        UInt32(iterations),
                        derivedPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }
        guard status == 0 else { throw Failure.wrongPassword }
        return SymmetricKey(data: derived)
    }

    static func pack(name: String, type: String, salt: Data, iv: Data, ciphertext: Data) -> Data {
        let meta = metaJSON(name: name, type: type, salt: salt, iv: iv)
        var out = Data()
        out.append(header)
        var len = UInt32(meta.count).littleEndian
        withUnsafeBytes(of: &len) { out.append(Data($0)) }
        out.append(meta)
        out.append(ciphertext)
        return out
    }

    static func metaJSON(name: String, type: String, salt: Data, iv: Data) -> Data {
        func esc(_ s: String) -> String {
            // Match JSON.stringify escaping: only quote, backslash, and controls are escaped.
            // (Foundation would also escape "/" as "\/", changing bytes versus the web format.)
            var out = ""
            for scalar in s.unicodeScalars {
                switch scalar {
                case "\"": out += "\\\""
                case "\\": out += "\\\\"
                case "\n": out += "\\n"
                case "\r": out += "\\r"
                case "\t": out += "\\t"
                default:
                    if scalar.value < 0x20 {
                        out += String(format: "\\u%04x", scalar.value)
                    } else {
                        out.unicodeScalars.append(scalar)
                    }
                }
            }
            return out
        }
        let json = "{\"v\":1,\"name\":\"\(esc(name))\",\"type\":\"\(esc(type))\","
            + "\"kdf\":\"PBKDF2-SHA256\",\"iterations\":\(iterations),"
            + "\"salt\":\"\(salt.base64EncodedString())\",\"iv\":\"\(iv.base64EncodedString())\"}"
        return Data(json.utf8)
    }

    static func unpack(_ blob: Data) throws -> Unpacked {
        guard blob.count >= header.count + 4,
              blob.prefix(header.count) == header else { throw Failure.notYord }
        let lenBytes = Array(blob[header.count..<header.count + 4])
        let metaLen = Int(lenBytes[0]) | (Int(lenBytes[1]) << 8) | (Int(lenBytes[2]) << 16) | (Int(lenBytes[3]) << 24)
        let metaStart = header.count + 4
        guard metaLen > 0, metaStart + metaLen <= blob.count,
              let metaObj = try? JSONSerialization.jsonObject(with: Data(blob[metaStart..<metaStart + metaLen])),
              let meta = metaObj as? [String: Any] else { throw Failure.corruptHeader }
        guard (meta["v"] as? NSNumber)?.intValue == 1,
              (meta["kdf"] as? String) == "PBKDF2-SHA256" else { throw Failure.unsupportedFormat }
        guard let salt = Data.decodedBase64(meta["salt"] as? String ?? ""),
              let iv = Data.decodedBase64(meta["iv"] as? String ?? ""),
              iv.count == 12 else { throw Failure.corruptHeader }
        let iterations = (meta["iterations"] as? NSNumber)?.intValue ?? FileEnvelope.iterations
        guard iterations > 0, iterations <= maxIterations else { throw Failure.unsupportedFormat }
        return Unpacked(
            name: (meta["name"] as? String) ?? "decrypted.bin",
            type: (meta["type"] as? String) ?? "application/octet-stream",
            salt: salt,
            iv: iv,
            iterations: iterations,
            ciphertext: Data(blob[(metaStart + metaLen)...])
        )
    }

    static func encrypt(plain: Data, password: String, name: String, type: String,
                        salt: Data, iv: Data) throws -> Data {
        guard !password.isEmpty else { throw Failure.emptyPassword }
        do {
            let key = try deriveKey(password: password, salt: salt, iterations: iterations)
            let sealed = try AES.GCM.seal(plain, using: key, nonce: AES.GCM.Nonce(data: iv))
            return pack(name: name, type: type, salt: salt, iv: iv,
                        ciphertext: sealed.ciphertext + sealed.tag)
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.wrongPassword
        }
    }

    static func encrypt(plain: Data, password: String, name: String, type: String) throws -> Data {
        try encrypt(plain: plain, password: password, name: name, type: type,
                    salt: PrivacyRandom.bytes(16), iv: PrivacyRandom.bytes(12))
    }

    static func decrypt(_ blob: Data, password: String) throws -> (name: String, type: String, data: Data) {
        guard !password.isEmpty else { throw Failure.emptyPassword }
        let unpacked = try unpack(blob)
        do {
            let key = try deriveKey(password: password, salt: unpacked.salt, iterations: unpacked.iterations)
            guard unpacked.ciphertext.count > 16 else { throw Failure.wrongPassword }
            let body = unpacked.ciphertext.dropLast(16)
            let tag = unpacked.ciphertext.suffix(16)
            let sealed = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: unpacked.iv),
                                               ciphertext: body, tag: tag)
            return (unpacked.name, unpacked.type, try AES.GCM.open(sealed, using: key))
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.wrongPassword
        }
    }
}

public struct EncryptFileEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let file = try PrivacyLimits.firstFile(input)
        let password = input.options.string("password")
        guard !password.isEmpty else {
            throw EngineError.invalidInput(slug: input.slug, message: "Enter a password.")
        }
        if progress.isCancelled { throw EngineError.cancelled }
        do {
            let sealed = try FileEnvelope.encrypt(
                plain: file.data, password: password, name: file.name,
                type: file.typeIdentifier ?? "")
            return ToolOutput(
                files: [NamedBytes(name: "\(file.name).enc", data: sealed, typeIdentifier: "application/octet-stream")],
                metadata: [
                    "encrypted": .bool(true),
                    "bytes": .number(Double(sealed.count)),
                    "algorithm": .string("AES-256-GCM"),
                ],
                notice: "The password is not stored. Recovery is impossible if it is lost."
            )
        } catch {
            throw EngineError.invalidInput(slug: input.slug, message: (error as? FileEnvelope.Failure)?.message ?? "Encryption failed.")
        }
    }
}

public struct DecryptFileEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let file = try PrivacyLimits.firstFile(input)
        let password = input.options.string("password")
        guard !password.isEmpty else {
            throw EngineError.invalidInput(slug: input.slug, message: "Enter a password.")
        }
        if progress.isCancelled { throw EngineError.cancelled }
        do {
            let result = try FileEnvelope.decrypt(file.data, password: password)
            return ToolOutput(
                files: [NamedBytes(name: result.name, data: result.data,
                                   typeIdentifier: result.type.isEmpty ? "application/octet-stream" : result.type)],
                metadata: [
                    "decrypted": .bool(true),
                    "bytes": .number(Double(result.data.count)),
                    "name": .string(result.name),
                ],
                notice: "Decrypted with PBKDF2-SHA256 (250,000 iterations) and AES-256-GCM."
            )
        } catch {
            throw EngineError.invalidInput(slug: input.slug, message: (error as? FileEnvelope.Failure)?.message ?? "Decryption failed.")
        }
    }
}
