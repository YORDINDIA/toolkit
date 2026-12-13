import Foundation

public enum PrivacyPackage {
    public static func engines() -> [String: any ToolEngine] {
        let envelopeEncrypt = EncryptFileEngine()
        let envelopeDecrypt = DecryptFileEngine()
        let exif = ExifEngine()
        let hash = HashGeneratorEngine()
        let jwt = JwtEngine()
        let keyPair = KeyPairEngine()
        let random = RandomGeneratorEngine()
        let totp = TotpEngine()
        return [
            "decrypt-file": envelopeDecrypt,
            "encrypt-file": envelopeEncrypt,
            "exif-remover": exif,
            "exif-viewer": exif,
            "file-hash": hash,
            "hash-generator": hash,
            "jwt-decoder": jwt,
            "jwt-generator": jwt,
            "jwt-inspect": jwt,
            "key-pair-generator": keyPair,
            "passphrase-generator": random,
            "password-generator": random,
            "pin-generator": random,
            "random-base64": random,
            "random-hex": random,
            "random-string": random,
            "rsa-key-generator": keyPair,
            "secret-generator": random,
            "ssh-key-generator": keyPair,
            "totp-generator": totp,
        ]
    }
}
