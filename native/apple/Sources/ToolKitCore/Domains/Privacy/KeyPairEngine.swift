import Foundation
import Security
import CryptoKit

/// Minimal DER building/parsing mirroring the web `jwkToPem` construction, so PEM
/// output matches the web format (SPKI public, PKCS#8 private, 64-column base64).
enum DER {
    static func length(_ n: Int) -> Data {
        if n < 128 { return Data([UInt8(n)]) }
        var bytes: [UInt8] = []
        var v = n
        while v > 0 { bytes.insert(UInt8(v & 0xff), at: 0); v >>= 8 }
        return Data([UInt8(0x80 | bytes.count)] + bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        out.append(length(content.count))
        out.append(content)
        return out
    }

    static func sequence(_ parts: [Data]) -> Data {
        tlv(0x30, parts.reduce(Data(), +))
    }

    static func integer(_ content: Data) -> Data { tlv(0x02, content) }
    static func octetString(_ content: Data) -> Data { tlv(0x04, content) }
    static func bitString(_ content: Data) -> Data { tlv(0x03, Data([0]) + content) }
    static func null() -> Data { Data([0x05, 0x00]) }

    static func pem(label: String, der: Data) -> String {
        let body = der.base64EncodedString().enumeratedSplit(into: 64)
        return "-----BEGIN \(label)-----\n\(body)\n-----END \(label)-----\n"
    }

    static func stripLeadingZero(_ data: Data) -> Data {
        var bytes = Array(data)
        while bytes.count > 1 && bytes[0] == 0 { bytes.removeFirst() }
        return Data(bytes)
    }

    struct Node {
        let tag: UInt8
        let content: Data
        let children: [Node]
    }

    static func parse(_ data: Data) -> Node? {
        var offset = 0
        return parseNode(Array(data), &offset, end: data.count)
    }

    private static func parseNode(_ bytes: [UInt8], _ offset: inout Int, end: Int) -> Node? {
        guard offset < end else { return nil }
        let tag = bytes[offset]; offset += 1
        guard offset < end else { return nil }
        var len = Int(bytes[offset]); offset += 1
        if len & 0x80 != 0 {
            let count = len & 0x7f
            guard count > 0, count <= 4, offset + count <= end else { return nil }
            len = 0
            for _ in 0..<count { len = (len << 8) | Int(bytes[offset]); offset += 1 }
        }
        guard offset + len <= end else { return nil }
        let content = Data(bytes[offset..<offset + len])
        var children: [Node] = []
        if tag == 0x30 || tag == 0x31 {
            var childOffset = 0
            let contentBytes = Array(content)
            while childOffset < contentBytes.count {
                guard let child = parseNode(contentBytes, &childOffset, end: contentBytes.count) else { break }
                children.append(child)
            }
        }
        offset += len
        return Node(tag: tag, content: content, children: children)
    }

    static func pemBody(_ pem: String, label: String) -> Data? {
        let lines = pem.components(separatedBy: "\n")
            .filter { !$0.hasPrefix("-----") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return Data.decodedBase64(lines.joined())
    }

    static func algorithmID(oid: Data, parameters: Data?) -> Data {
        var parts = [tlv(0x06, oid)]
        if let parameters { parts.append(parameters) }
        return sequence(parts)
    }

    static let oidRSA = Data([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01])
    static let oidECPublicKey = Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01])
    static let oidP256 = Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07])
    static let oidEd25519 = Data([0x2B, 0x65, 0x70])

    static func pkcs8(algorithmID: Data, privateKey: Data) -> Data {
        sequence([integer(Data([0])), algorithmID, octetString(privateKey)])
    }

    static func spki(algorithmID: Data, subjectPublicKey: Data) -> Data {
        sequence([algorithmID, bitString(subjectPublicKey)])
    }
}

private extension String {
    func enumeratedSplit(into size: Int) -> String {
        var lines: [String] = []
        var index = startIndex
        while index < endIndex {
            let end = self.index(index, offsetBy: size, limitedBy: endIndex) ?? endIndex
            lines.append(String(self[index..<end]))
            index = end
        }
        return lines.joined(separator: "\n")
    }
}

struct GeneratedKeyPair {
    let kind: String
    let algorithm: String
    let publicPEM: String
    let privatePEM: String
    let publicJWK: [String: String]
    let sshPublic: String
    let fingerprint: String
}

enum KeyPairGenerate {
    static func fingerprint(raw: Data) -> String {
        let hex = Data(Array(SHA256.hash(data: raw))).privacyHex
        return stride(from: 0, to: hex.count, by: 2).map { i in
            String(hex[hex.index(hex.startIndex, offsetBy: i)..<hex.index(hex.startIndex, offsetBy: i + 2)])
        }.joined(separator: ":")
    }

    static func sshString(_ data: Data) -> Data {
        var out = Data([UInt8((data.count >> 24) & 0xff), UInt8((data.count >> 16) & 0xff),
                        UInt8((data.count >> 8) & 0xff), UInt8(data.count & 0xff)])
        out.append(data)
        return out
    }

    static func jwkJSON(_ jwk: [String: String]) -> String {
        let object = jwk.mapValues { $0 as NSString }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
        return String(data: data, encoding: .utf8)!
    }

    static func generate(kind: String, bits: Int) throws -> GeneratedKeyPair {
        switch kind {
        case "rsa": return try generateRSA(bits: bits)
        case "ecdsa": return try generateECDSA()
        default: return try generateEd25519()
        }
    }

    private static func secKeyError() -> Error {
        EngineError.invalidInput(slug: "key-pair-generator", message: "Key generation failed.")
    }

    private static func makeRSA(bits: Int, slug: String) throws -> SecKey {
        let clamped = max(2048, min(4096, bits))
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: clamped,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            throw EngineError.invalidInput(slug: slug, message: "Key generation failed.")
        }
        return key
    }

    private static func generateRSA(bits: Int) throws -> GeneratedKeyPair {
        let clamped = max(2048, min(4096, bits))
        let privateKey = try makeRSA(bits: clamped, slug: "rsa-key-generator")
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else { throw secKeyError() }
        var error: Unmanaged<CFError>?
        guard let spki = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
              let pkcs1 = SecKeyCopyExternalRepresentation(privateKey, &error) as Data?,
              let pkcs1Node = DER.parse(pkcs1), pkcs1Node.tag == 0x30, pkcs1Node.children.count == 9
        else { throw secKeyError() }
        // PKCS#1 children: version, n, e, d, p, q, dp, dq, qi. The SecKey external
        // representation of an RSA private key is PKCS#1, so wrap it in PKCS#8 for PEM.
        let names = ["version", "n", "e", "d", "p", "q", "dp", "dq", "qi"]
        var components: [String: Data] = [:]
        for (index, child) in pkcs1Node.children.enumerated() {
            components[names[index]] = child.content
        }
        let n = DER.stripLeadingZero(components["n"] ?? Data())
        let e = components["e"] ?? Data()
        let algID = DER.algorithmID(oid: DER.oidRSA, parameters: DER.null())
        let publicPEM = DER.pem(label: "PUBLIC KEY", der: spki)
        let privatePEM = DER.pem(label: "PRIVATE KEY", der: DER.pkcs8(algorithmID: algID, privateKey: pkcs1))
        func b64u(_ d: Data) -> String { Data.base64URL(DER.stripLeadingZero(d)) }
        let jwk: [String: String] = [
            "kty": "RSA", "n": b64u(components["n"] ?? Data()), "e": Data.base64URL(e),
            "d": b64u(components["d"] ?? Data()), "p": b64u(components["p"] ?? Data()),
            "q": b64u(components["q"] ?? Data()), "dp": Data.base64URL(components["dp"] ?? Data()),
            "dq": Data.base64URL(components["dq"] ?? Data()), "qi": Data.base64URL(components["qi"] ?? Data()),
        ]
        var nPadded = n
        if let first = n.first, first & 0x80 != 0 { nPadded = Data([0]) + n }
        let blob = KeyPairGenerate.sshString(Data("ssh-rsa".utf8))
            + KeyPairGenerate.sshString(e) + KeyPairGenerate.sshString(nPadded)
        let ssh = "ssh-rsa \(blob.base64EncodedString())"
        return GeneratedKeyPair(
            kind: "rsa", algorithm: "RSA-\(clamped)", publicPEM: publicPEM, privatePEM: privatePEM,
            publicJWK: jwk, sshPublic: ssh, fingerprint: fingerprint(raw: e + n))
    }

    private static func generateECDSA() throws -> GeneratedKeyPair {
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attrs as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let point = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
              let external = SecKeyCopyExternalRepresentation(privateKey, &error) as Data?,
              external.count == 97, point.count == 65
        else { throw secKeyError() }
        // SecKey EC private external form is the 65-byte point followed by the 32-byte scalar.
        let scalar = Data(external.dropFirst(65))
        let algID = DER.sequence([DER.tlv(0x06, DER.oidECPublicKey), DER.tlv(0x06, DER.oidP256)])
        let sec1 = DER.sequence([DER.integer(Data([1])), DER.octetString(scalar), DER.tlv(0x81, point)])
        let publicPEM = DER.pem(label: "PUBLIC KEY", der: DER.spki(algorithmID: algID, subjectPublicKey: point))
        let privatePEM = DER.pem(label: "PRIVATE KEY", der: DER.pkcs8(algorithmID: algID, privateKey: sec1))
        let x = Data(point.dropFirst(1).prefix(32))
        let y = Data(point.dropFirst(33).prefix(32))
        let jwk: [String: String] = [
            "kty": "EC", "crv": "P-256",
            "x": Data.base64URL(x), "y": Data.base64URL(y), "d": Data.base64URL(scalar),
        ]
        let blob = KeyPairGenerate.sshString(Data("ecdsa-sha2-nistp256".utf8))
            + KeyPairGenerate.sshString(Data("nistp256".utf8))
            + KeyPairGenerate.sshString(point)
        return GeneratedKeyPair(
            kind: "ecdsa", algorithm: "ECDSA P-256", publicPEM: publicPEM, privatePEM: privatePEM,
            publicJWK: jwk, sshPublic: "ecdsa-sha2-nistp256 \(blob.base64EncodedString())",
            fingerprint: fingerprint(raw: x + y))
    }

    private static func generateEd25519() throws -> GeneratedKeyPair {
        let privateKey = Curve25519.Signing.PrivateKey()
        let seed = privateKey.rawRepresentation
        let publicBytes = privateKey.publicKey.rawRepresentation
        let algID = DER.algorithmID(oid: DER.oidEd25519, parameters: nil)
        let inner = Data([0x04, 0x20]) + seed
        let publicPEM = DER.pem(label: "PUBLIC KEY", der: DER.spki(algorithmID: algID, subjectPublicKey: publicBytes))
        let privatePEM = DER.pem(label: "PRIVATE KEY", der: DER.pkcs8(algorithmID: algID, privateKey: inner))
        let jwk: [String: String] = [
            "kty": "OKP", "crv": "Ed25519",
            "x": Data.base64URL(publicBytes), "d": Data.base64URL(seed),
        ]
        let blob = KeyPairGenerate.sshString(Data("ssh-ed25519".utf8)) + KeyPairGenerate.sshString(publicBytes)
        return GeneratedKeyPair(
            kind: "ed25519", algorithm: "Ed25519", publicPEM: publicPEM, privatePEM: privatePEM,
            publicJWK: jwk, sshPublic: "ssh-ed25519 \(blob.base64EncodedString())",
            fingerprint: fingerprint(raw: publicBytes))
    }
}

/// Parse-back helpers used by tests (and available to callers) to prove generated PEMs load.
enum KeyPairSupport {
    static func secKeyFromPublicPEM(_ pem: String, keyType: String) -> SecKey? {
        guard let der = DER.pemBody(pem, label: "PUBLIC KEY") else { return nil }
        var error: Unmanaged<CFError>?
        if keyType == kSecAttrKeyTypeECSECPrimeRandom as String {
            // SecKeyCreateWithData expects the ANSI X9.63 point, not SPKI, for EC keys.
            guard let bitString = spkiBitString(der), bitString.count >= 65 else { return nil }
            return SecKeyCreateWithData(Data(bitString) as CFData,
                [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                 kSecAttrKeyClass as String: kSecAttrKeyClassPublic] as CFDictionary, &error)
        }
        return SecKeyCreateWithData(der as CFData,
            [kSecAttrKeyType as String: keyType as CFString,
             kSecAttrKeyClass as String: kSecAttrKeyClassPublic] as CFDictionary, &error)
    }

    static func secKeyFromPrivatePEM(_ pem: String, keyType: String) -> SecKey? {
        guard let der = DER.pemBody(pem, label: "PRIVATE KEY"),
              let pkcs8 = DER.parse(der),
              pkcs8.children.count >= 3,
              pkcs8.children[2].tag == 0x04 else { return nil }
        let inner = pkcs8.children[2].content
        var error: Unmanaged<CFError>?
        if keyType == kSecAttrKeyTypeECSECPrimeRandom as String {
            // Rebuild the SecKey external form (point || scalar) from the SEC1 key.
            guard let sec1 = DER.parse(inner), sec1.children.count >= 3 else { return nil }
            let scalar = sec1.children[1].content
            let point = sec1.children[2].content
            return SecKeyCreateWithData((point + scalar) as CFData,
                [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                 kSecAttrKeyClass as String: kSecAttrKeyClassPrivate] as CFDictionary, &error)
        }
        // RSA: inner OCTET STRING holds the PKCS#1 key, which SecKeyCreateWithData accepts.
        return SecKeyCreateWithData(inner as CFData,
            [kSecAttrKeyType as String: keyType as CFString,
             kSecAttrKeyClass as String: kSecAttrKeyClassPrivate] as CFDictionary, &error)
    }

    static func ed25519Seed(fromPrivatePEM pem: String) -> Data? {
        guard let der = DER.pemBody(pem, label: "PRIVATE KEY"),
              let pkcs8 = DER.parse(der), pkcs8.children.count >= 3 else { return nil }
        let inner = pkcs8.children[2].content
        guard inner.count == 34, inner.first == 0x04 else { return nil }
        return Data(inner.dropFirst(2))
    }

    static func spkiBitString(_ der: Data) -> Data? {
        guard let node = DER.parse(der), node.children.count >= 2,
              node.children[1].tag == 0x03, let first = node.children[1].content.first, first == 0 else { return nil }
        return Data(node.children[1].content.dropFirst())
    }
}

public struct KeyPairEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        if progress.isCancelled { throw EngineError.cancelled }
        let presetKind = input.options.string("kind")
        var kind = "ed25519"
        if presetKind == "ssh" {
            kind = input.options.string("algorithm", default: "ed25519") == "rsa" ? "rsa" : "ed25519"
        } else if presetKind == "rsa" || slug == "rsa-key-generator" {
            kind = "rsa"
        } else if presetKind == "ssh" || slug == "ssh-key-generator" {
            kind = input.options.string("algorithm", default: "ed25519") == "rsa" ? "rsa" : "ed25519"
        } else {
            let selected = input.options.string("algorithm", default: "ed25519").lowercased()
            if selected == "rsa" { kind = "rsa" }
            else if selected == "ecdsa" || selected == "ec" { kind = "ecdsa" }
        }
        let bits = max(2048, min(4096, input.options.int("bits", default: 2048)))
        let pair: GeneratedKeyPair
        do {
            pair = try KeyPairGenerate.generate(kind: kind, bits: bits)
        } catch let error as EngineError {
            throw error
        } catch {
            throw EngineError.invalidInput(slug: slug, message: "Key generation failed.")
        }
        if progress.isCancelled { throw EngineError.cancelled }
        var files = [
            NamedBytes(name: "\(kind)_public.pem", data: Data(pair.publicPEM.utf8), typeIdentifier: "text/plain"),
            NamedBytes(name: "\(kind)_private.pem", data: Data(pair.privatePEM.utf8), typeIdentifier: "text/plain"),
            NamedBytes(name: "\(kind)_public.jwk.json", data: Data(KeyPairGenerate.jwkJSON(pair.publicJWK).utf8), typeIdentifier: "application/json"),
        ]
        if presetKind == "ssh" || slug == "ssh-key-generator" {
            files.append(NamedBytes(name: "id.pub", data: Data("\(pair.sshPublic)\n".utf8), typeIdentifier: "text/plain"))
        }
        return ToolOutput(
            text: "\(pair.sshPublic)\n\nFingerprint SHA256: \(pair.fingerprint)",
            files: files,
            metadata: [
                "algorithm": .string(pair.algorithm),
                "kind": .string(kind),
                "fingerprint": .string(pair.fingerprint),
            ],
            notice: "PEM keys are SPKI (public) and PKCS#8 (private). SSH private keys in OpenSSH format need bcrypt KDF and are not generated here; convert the PKCS#8 key with ssh-keygen if needed."
        )
    }
}
