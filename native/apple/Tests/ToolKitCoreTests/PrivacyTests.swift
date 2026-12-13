import Foundation
import XCTest
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
@testable import ToolKitCore

final class PrivacyTests: XCTestCase {
    private var engines: [String: any ToolEngine] { PrivacyPackage.engines() }

    private func run(_ slug: String, _ input: ToolInput) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        return try await engine.run(input)
    }

    private func bag(_ values: [String: OptionValue]) -> OptionBag { OptionBag(values: values) }

    // MARK: Factory

    func testFactoryRegistersExactly20PrivacySlugs() {
        let expected: Set<String> = [
            "decrypt-file", "encrypt-file", "exif-remover", "exif-viewer", "file-hash", "hash-generator",
            "jwt-decoder", "jwt-generator", "jwt-inspect", "key-pair-generator", "passphrase-generator",
            "password-generator", "pin-generator", "random-base64", "random-hex", "random-string",
            "rsa-key-generator", "secret-generator", "ssh-key-generator", "totp-generator",
        ]
        XCTAssertEqual(Set(PrivacyPackage.engines().keys), expected)
    }

    // MARK: File envelope

    func testEncryptDecryptRoundTripThroughEngines() async throws {
        let file = NamedBytes(name: "note.txt", data: Data("hello toolkit".utf8), typeIdentifier: "text/plain")
        let encrypted = try await run("encrypt-file", ToolInput(
            slug: "encrypt-file", files: [file],
            options: bag(["password": .string("correct horse battery staple"), "mode": .string("encrypt")])))
        XCTAssertEqual(encrypted.files.count, 1)
        XCTAssertEqual(encrypted.files[0].name, "note.txt.enc")
        XCTAssertTrue(encrypted.files[0].data.prefix(12) == Data("YORD-ENC-v1\n".utf8))

        let decrypted = try await run("decrypt-file", ToolInput(
            slug: "decrypt-file", files: [encrypted.files[0]],
            options: bag(["password": .string("correct horse battery staple"), "mode": .string("decrypt")])))
        XCTAssertEqual(decrypted.files[0].name, "note.txt")
        XCTAssertEqual(String(data: decrypted.files[0].data, encoding: .utf8), "hello toolkit")
        // Secrets must not leak into metadata or notice.
        XCTAssertFalse((decrypted.notice ?? "").contains("correct horse"))
        for value in decrypted.metadata.values {
            if case .string(let s) = value { XCTAssertFalse(s.contains("correct horse")) }
        }
    }

    func testKnownAnswerDecryptOfWebFormatBlob() throws {
        // Built outside Swift (Python hashlib.pbkdf2_hmac + AESGCM) with salt 0...15, iv 0...11.
        let blobB64 = "WU9SRC1FTkMtdjEKkQAAAHsidiI6MSwibmFtZSI6Im5vdGUudHh0IiwidHlwZSI6InRleHQvcGxhaW4iLCJrZGYiOiJQQktERjItU0hBMjU2IiwiaXRlcmF0aW9ucyI6MjUwMDAwLCJzYWx0IjoiQUFFQ0F3UUZCZ2NJQ1FvTERBME9Edz09IiwiaXYiOiJBQUVDQXdRRkJnY0lDUW9MIn3m9BN50vsuJ/1Yi4qnPyNALkeYLy+JHN6/PIpGGA=="
        let blob = try XCTUnwrap(Data(base64Encoded: blobB64))
        let result = try FileEnvelope.decrypt(blob, password: "correct horse battery staple")
        XCTAssertEqual(result.name, "note.txt")
        XCTAssertEqual(result.type, "text/plain")
        XCTAssertEqual(String(data: result.data, encoding: .utf8), "hello toolkit")

        // Byte-identical re-encryption with the same salt/iv proves the header/meta layout matches the web.
        let salt = Data((0..<16).map { UInt8($0) })
        let iv = Data((0..<12).map { UInt8($0) })
        let rebuilt = try FileEnvelope.encrypt(plain: Data("hello toolkit".utf8),
                                               password: "correct horse battery staple",
                                               name: "note.txt", type: "text/plain", salt: salt, iv: iv)
        XCTAssertEqual(rebuilt, blob)

        XCTAssertThrowsError(try FileEnvelope.decrypt(blob, password: "wrong password")) { error in
            XCTAssertEqual((error as? FileEnvelope.Failure), .wrongPassword)
        }
        XCTAssertThrowsError(try FileEnvelope.decrypt(Data("not encrypted".utf8), password: "x")) { error in
            XCTAssertEqual((error as? FileEnvelope.Failure), .notYord)
        }
    }

    func testEncryptFileRequiresPasswordAndFile() async throws {
        let file = NamedBytes(name: "a.txt", data: Data("x".utf8))
        do {
            _ = try await run("encrypt-file", ToolInput(slug: "encrypt-file", files: [file], options: bag(["password": .string("")])))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
        do {
            _ = try await run("decrypt-file", ToolInput(slug: "decrypt-file", options: bag(["password": .string("pw")])))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    // MARK: Hash

    func testHashGeneratorKnownVectors() async throws {
        let sha256 = try await run("hash-generator", ToolInput(
            slug: "hash-generator", text: "abc",
            options: bag(["source": .string("text"), "algorithm": .string("SHA-256")])))
        XCTAssertEqual(sha256.text, "SHA-256 (text): ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let sha1 = try await run("hash-generator", ToolInput(
            slug: "hash-generator", text: "abc",
            options: bag(["algorithm": .string("SHA-1")])))
        XCTAssertEqual(sha1.text, "SHA-1 (text): a9993e364706816aba3e25717850c26c9cd0d89d")
    }

    func testFileHashAndHmac() async throws {
        let file = NamedBytes(name: "abc.bin", data: Data("abc".utf8))
        let out = try await run("file-hash", ToolInput(
            slug: "file-hash", files: [file],
            options: bag(["source": .string("file"), "algorithm": .string("SHA-256")])))
        XCTAssertEqual(out.text, "SHA-256 (abc.bin): ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let hmacOut = try await run("hash-generator", ToolInput(
            slug: "hash-generator", text: "The quick brown fox jumps over the lazy dog",
            options: bag(["algorithm": .string("SHA-256"), "secret": .string("key")])))
        XCTAssertEqual(hmacOut.text, "HMAC-SHA-256 (text): f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
    }

    // MARK: JWT

    func testJwtGenerateInspectVerifyAndTamper() async throws {
        let generated = try await run("jwt-generator", ToolInput(
            slug: "jwt-generator", text: "{\"sub\":\"123\"}",
            options: bag(["mode": .string("generator"), "secret": .string("secret"), "algorithm": .string("HS256")])))
        let token = try XCTUnwrap(generated.text)
        XCTAssertEqual(token.split(separator: ".").count, 3)
        XCTAssertFalse(token.contains("secret"))

        let inspected = try await run("jwt-inspect", ToolInput(
            slug: "jwt-inspect", text: token,
            options: bag(["mode": .string("inspect"), "secret": .string("secret")])))
        XCTAssertTrue(inspected.text?.contains("Signature: true") ?? false, inspected.text ?? "")
        XCTAssertTrue(inspected.text?.contains("Algorithm: HS256") ?? false)

        let wrongSecret = try await run("jwt-inspect", ToolInput(
            slug: "jwt-inspect", text: token,
            options: bag(["mode": .string("inspect"), "secret": .string("wrong")])))
        XCTAssertTrue(wrongSecret.text?.contains("Signature: false") ?? false, wrongSecret.text ?? "")

        // Tampered payload segment must not verify.
        var parts = token.split(separator: ".").map(String.init)
        parts[1] = Data.base64URL(Data("{\"sub\":\"999\"}".utf8))
        let tampered = parts.joined(separator: ".")
        let tamperedOut = try await run("jwt-inspect", ToolInput(
            slug: "jwt-inspect", text: tampered,
            options: bag(["mode": .string("inspect"), "secret": .string("secret")])))
        XCTAssertTrue(tamperedOut.text?.contains("Signature: false") ?? false, tamperedOut.text ?? "")
    }

    func testJwtDecodeNotCheckedAndNonHmacNotice() async throws {
        // Header {"alg":"RS256","typ":"JWT"}, payload {"sub":"1"}, fake signature.
        let token = "\(Data.base64URL(Data("{\"alg\":\"RS256\",\"typ\":\"JWT\"}".utf8))).\(Data.base64URL(Data("{\"sub\":\"1\"}".utf8))).abc"
        let decoded = try await run("jwt-decoder", ToolInput(
            slug: "jwt-decoder", text: token, options: bag(["mode": .string("decoder")])))
        XCTAssertTrue(decoded.text?.contains("Algorithm: RS256") ?? false)
        XCTAssertTrue(decoded.text?.contains("Signature: not checked") ?? false)

        let inspected = try await run("jwt-inspect", ToolInput(
            slug: "jwt-inspect", text: token,
            options: bag(["mode": .string("inspect"), "secret": .string("secret")])))
        XCTAssertTrue(inspected.text?.contains("Only HMAC JWTs") ?? false, inspected.text ?? "")

        let noSecret = try await run("jwt-inspect", ToolInput(slug: "jwt-inspect", text: token))
        XCTAssertTrue((noSecret.notice ?? "").contains("RS/PS/ES/EdDSA"))
    }

    // MARK: Random generators

    func testPasswordGeneratorCharsetsAndLength() async throws {
        let out = try await run("password-generator", ToolInput(
            slug: "password-generator",
            options: bag(["mode": .string("password"), "length": .number(20), "howMany": .number(1),
                          "lower": .bool(true), "upper": .bool(true), "digits": .bool(true),
                          "symbols": .bool(true), "avoidAmbiguous": .bool(true)])))
        let password = try XCTUnwrap(out.text)
        XCTAssertEqual(password.count, 20)
        XCTAssertTrue(password.contains(where: { $0.isLowercase }))
        XCTAssertTrue(password.contains(where: { $0.isUppercase }))
        XCTAssertTrue(password.contains(where: { $0.isNumber }))
        XCTAssertTrue(password.contains(where: { "!@#$%^&*()-_=+[]{};:,.?/".contains($0) }))
        XCTAssertFalse(password.contains(where: { "0O1lI|`'\"".contains($0) }))
        XCTAssertNotNil(out.metadata["entropyBits"])
    }

    func testPinPassphraseHexBase64StringSecretModes() async throws {
        let pin = try await run("pin-generator", ToolInput(
            slug: "pin-generator", options: bag(["mode": .string("pin"), "length": .number(6)])))
        XCTAssertTrue(try XCTUnwrap(pin.text).allSatisfy { $0.isNumber })
        XCTAssertEqual(pin.text?.count, 6)

        let phrase = try await run("passphrase-generator", ToolInput(
            slug: "passphrase-generator",
            options: bag(["mode": .string("passphrase"), "words": .number(4), "separator": .string("-")])))
        let parts = try XCTUnwrap(phrase.text).split(separator: "-").map(String.init)
        XCTAssertEqual(parts.count, 4)
        for part in parts { XCTAssertTrue(RandomCharsets.words.contains(part), part) }

        let hex = try await run("random-hex", ToolInput(
            slug: "random-hex", options: bag(["mode": .string("hex"), "bytes": .number(16)])))
        XCTAssertEqual(hex.text?.count, 32)
        XCTAssertTrue(try XCTUnwrap(hex.text).allSatisfy { "0123456789abcdef".contains($0) })

        let b64 = try await run("random-base64", ToolInput(
            slug: "random-base64", options: bag(["mode": .string("base64"), "bytes": .number(32)])))
        XCTAssertEqual(b64.text?.count, 43)
        XCTAssertFalse(try XCTUnwrap(b64.text).contains("="))
        XCTAssertFalse(try XCTUnwrap(b64.text).contains("+"))

        let str = try await run("random-string", ToolInput(
            slug: "random-string",
            options: bag(["mode": .string("string"), "length": .number(32),
                          "charset": .string("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-")])))
        XCTAssertEqual(str.text?.count, 32)
        XCTAssertTrue(try XCTUnwrap(str.text).allSatisfy { "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-".contains($0) })

        let secretHex = try await run("secret-generator", ToolInput(
            slug: "secret-generator",
            options: bag(["mode": .string("secret"), "bytes": .number(32), "encoding": .string("hex")])))
        XCTAssertEqual(secretHex.text?.count, 64)
        let secretB64 = try await run("secret-generator", ToolInput(
            slug: "secret-generator",
            options: bag(["mode": .string("secret"), "bytes": .number(32), "encoding": .string("base64url")])))
        XCTAssertEqual(secretB64.text?.count, 43)
    }

    // MARK: TOTP

    func testTotpRfcVectors() throws {
        // Base32 of ASCII "12345678901234567890".
        let sha1Secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, counter: 0, digits: 6), "755224")
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, counter: 1, digits: 6), "287082")
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, counter: 2, digits: 6), "359152")
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, counter: 1, digits: 8), "94287082")
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, atEpochSeconds: 59, period: 30, digits: 8), "94287082")
        XCTAssertEqual(try TotpSupport.totp(secret: sha1Secret, atEpochSeconds: 1_111_111_105, period: 30, digits: 8), "07081804")
        // RFC 6238 SHA-256 / SHA-512 secrets (32 / 64 ASCII bytes) at t=59, 8 digits.
        let sha256Secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA===="
        XCTAssertEqual(try TotpSupport.totp(secret: sha256Secret, counter: 1, digits: 8, algorithm: "SHA-256"), "46119246")
        let sha512Secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA="
        XCTAssertEqual(try TotpSupport.totp(secret: sha512Secret, counter: 1, digits: 8, algorithm: "SHA-512"), "90693936")
        XCTAssertThrowsError(try TotpSupport.totp(secret: "ABC$", counter: 0, digits: 6))
    }

    func testTotpEngineSecretAndOtpauthPaths() async throws {
        let sha1Secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let out = try await run("totp-generator", ToolInput(
            slug: "totp-generator",
            options: bag(["secret": .string(sha1Secret), "digits": .string("8"), "period": .number(30),
                          "algorithm": .string("SHA-1"), "at": .number(59)])))
        XCTAssertTrue(out.text?.contains("Code: 94287082") ?? false, out.text ?? "")
        XCTAssertEqual(out.metadata["code"], .string("94287082"))

        let uriOut = try await run("totp-generator", ToolInput(
            slug: "totp-generator",
            text: "otpauth://totp/Example:alice@example.com?secret=\(sha1Secret)&issuer=Example&algorithm=SHA1&digits=8&period=30",
            options: bag(["at": .number(59)])))
        XCTAssertTrue(uriOut.text?.contains("Code: 94287082") ?? false, uriOut.text ?? "")
        XCTAssertTrue(uriOut.text?.contains("alice@example.com") ?? false)

        let hotpOut = try await run("totp-generator", ToolInput(
            slug: "totp-generator",
            text: "otpauth://hotp/Example:alice@example.com?secret=\(sha1Secret)&issuer=Example&counter=0"))
        XCTAssertTrue(hotpOut.text?.contains("Code: 755224") ?? false, hotpOut.text ?? "")
    }

    // MARK: Key pairs

    func testEd25519KeyPairParsesBackAndSigns() async throws {
        let out = try await run("key-pair-generator", ToolInput(
            slug: "key-pair-generator",
            options: bag(["kind": .string("generic"), "algorithm": .string("ed25519")])))
        XCTAssertTrue(out.text?.hasPrefix("ssh-ed25519 ") ?? false, out.text ?? "")
        let names = out.files.map(\.name)
        XCTAssertEqual(Set(names), ["ed25519_public.pem", "ed25519_private.pem", "ed25519_public.jwk.json"])
        let privatePEM = try XCTUnwrap(out.files.first { $0.name == "ed25519_private.pem" })
            .data.utf8String()
        let seed = try XCTUnwrap(KeyPairSupport.ed25519Seed(fromPrivatePEM: privatePEM))
        let signingKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
        let message = Data("toolkit".utf8)
        let signature = try signingKey.signature(for: message)
        XCTAssertTrue(signingKey.publicKey.isValidSignature(signature, for: message))
        XCTAssertFalse(signingKey.publicKey.isValidSignature(signature, for: Data("tampered".utf8)))
    }

    func testSshKeyGeneratorAddsIdPub() async throws {
        let out = try await run("ssh-key-generator", ToolInput(
            slug: "ssh-key-generator",
            options: bag(["kind": .string("ssh"), "algorithm": .string("ed25519")])))
        XCTAssertTrue(out.files.contains { $0.name == "id.pub" })
        XCTAssertTrue(out.text?.hasPrefix("ssh-ed25519 ") ?? false)
    }

    func testRsaKeyPairParsesBackAndSigns() async throws {
        let out = try await run("rsa-key-generator", ToolInput(
            slug: "rsa-key-generator",
            options: bag(["kind": .string("rsa"), "bits": .string("2048")])))
        XCTAssertTrue(out.text?.hasPrefix("ssh-rsa ") ?? false, out.text ?? "")
        let publicPEM = try XCTUnwrap(out.files.first { $0.name == "rsa_public.pem" }).data.utf8String()
        let privatePEM = try XCTUnwrap(out.files.first { $0.name == "rsa_private.pem" }).data.utf8String()
        XCTAssertTrue(publicPEM.hasPrefix("-----BEGIN PUBLIC KEY-----"))
        XCTAssertTrue(privatePEM.hasPrefix("-----BEGIN PRIVATE KEY-----"))
        let publicKey = try XCTUnwrap(KeyPairSupport.secKeyFromPublicPEM(publicPEM, keyType: kSecAttrKeyTypeRSA as String))
        let privateKey = try XCTUnwrap(KeyPairSupport.secKeyFromPrivatePEM(privatePEM, keyType: kSecAttrKeyTypeRSA as String))
        let message = Data("toolkit".utf8)
        var signError: Unmanaged<CFError>?
        let signature = try XCTUnwrap(SecKeyCreateSignature(privateKey, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, &signError) as Data?)
        var verifyError: Unmanaged<CFError>?
        let ok = SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, &verifyError)
        XCTAssertTrue(ok, String(describing: verifyError?.takeUnretainedValue()))
    }

    func testEcdsaKeyPairParsesBackAndSigns() async throws {
        let out = try await run("key-pair-generator", ToolInput(
            slug: "key-pair-generator",
            options: bag(["kind": .string("generic"), "algorithm": .string("ecdsa")])))
        XCTAssertTrue(out.text?.hasPrefix("ecdsa-sha2-nistp256 ") ?? false, out.text ?? "")
        let publicPEM = try XCTUnwrap(out.files.first { $0.name == "ecdsa_public.pem" }).data.utf8String()
        let privatePEM = try XCTUnwrap(out.files.first { $0.name == "ecdsa_private.pem" }).data.utf8String()
        let publicKey = try XCTUnwrap(KeyPairSupport.secKeyFromPublicPEM(publicPEM, keyType: kSecAttrKeyTypeECSECPrimeRandom as String))
        let privateKey = try XCTUnwrap(KeyPairSupport.secKeyFromPrivatePEM(privatePEM, keyType: kSecAttrKeyTypeECSECPrimeRandom as String))
        let message = Data("toolkit".utf8)
        var signError: Unmanaged<CFError>?
        let signature = try XCTUnwrap(SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256, message as CFData, &signError) as Data?)
        var verifyError: Unmanaged<CFError>?
        let ok = SecKeyVerifySignature(publicKey, .ecdsaSignatureMessageX962SHA256, message as CFData, signature as CFData, &verifyError)
        XCTAssertTrue(ok, String(describing: verifyError?.takeUnretainedValue()))
    }

    // MARK: EXIF

    private func makeJPEGWithGPS() throws -> Data {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [String: Any] = [
            "{TIFF}": [
                kCGImagePropertyTIFFMake as String: "TestCam",
                kCGImagePropertyTIFFModel as String: "Model X",
            ],
            "{GPS}": [
                kCGImagePropertyGPSLatitude as String: 37.7749,
                kCGImagePropertyGPSLongitude as String: 122.4194,
                kCGImagePropertyGPSLatitudeRef as String: "N",
                kCGImagePropertyGPSLongitudeRef as String: "W",
            ],
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return Data(data)
    }

    func testExifViewerShowsGpsAndRemoverStripsIt() async throws {
        let jpeg = try makeJPEGWithGPS()
        let file = NamedBytes(name: "photo.jpg", data: jpeg, typeIdentifier: "image/jpeg")

        let viewed = try await run("exif-viewer", ToolInput(
            slug: "exif-viewer", files: [file], options: bag(["mode": .string("view")])))
        XCTAssertEqual(viewed.metadata["hasGps"], .bool(true))
        XCTAssertTrue(viewed.text?.contains("GPSLatitude") ?? false, viewed.text ?? "")
        XCTAssertTrue(viewed.text?.contains("TestCam") ?? false, viewed.text ?? "")

        let removed = try await run("exif-remover", ToolInput(
            slug: "exif-remover", files: [file], options: bag(["mode": .string("remove")])))
        let clean = try XCTUnwrap(removed.files.first)
        XCTAssertEqual(clean.name, "clean-photo.jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(clean.data as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        for sectionKey in ["{GPS}", "{Exif}", "{TIFF}"] {
            XCTAssertNil(props[sectionKey], "section \(sectionKey) survived in \(props.keys)")
        }
        XCTAssertFalse(ExifSupport.hasMetadataProperties(clean.data))
    }

    func testExifViewerOnPlainPngHasNoFields() async throws {
        let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [:] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let file = NamedBytes(name: "plain.png", data: Data(data), typeIdentifier: "image/png")
        let viewed = try await run("exif-viewer", ToolInput(slug: "exif-viewer", files: [file]))
        XCTAssertEqual(viewed.metadata["hasGps"], .bool(false))
        XCTAssertTrue(viewed.text?.contains("No EXIF found") ?? false, viewed.text ?? "")
    }
}

private extension Data {
    func utf8String() -> String { String(data: self, encoding: .utf8) ?? "" }
}
