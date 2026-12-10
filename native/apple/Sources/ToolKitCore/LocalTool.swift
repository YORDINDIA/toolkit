import Foundation

public enum LocalTool: String, CaseIterable, Identifiable, Sendable {
    case base64 = "base64"
    case base64Decode = "base64-decode"
    case urlEncode = "url-encoder"
    case urlDecode = "url-decoder"
    case htmlEntities = "html-entities"
    case wordCounter = "word-counter"
    case characterCounter = "character-counter"
    case lineCounter = "line-counter"
    case removeEmptyLines = "remove-empty-lines"
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .wordCounter: return "Word Counter"
        case .characterCounter: return "Character Counter"
        case .lineCounter: return "Line Counter"
        case .removeEmptyLines: return "Remove Empty Lines"
        case .base64: return "Base64"
        case .base64Decode: return "Base64 Decode"
        case .urlEncode: return "URL Encoder"
        case .urlDecode: return "URL Decoder"
        case .htmlEntities: return "HTML Entities"
        }
    }
    public static let limit = 262_144
    public enum Problem: LocalizedError {
        case tooLarge, base64, percent
        public var errorDescription: String? {
            switch self {
            case .tooLarge: return "Choose text no larger than 256 KiB."
            case .base64: return "Invalid Base64 characters, length, or padding."
            case .percent: return "Invalid percent encoding or UTF-8."
            }
        }
    }
    public func run(_ text: String, decode: Bool = false, dataURL: Bool = false, fullURI: Bool = false) throws -> String {
        guard text.utf8.count <= Self.limit else { throw Problem.tooLarge }
        switch self {
        case .wordCounter: return Self.countWords(text)
        case .characterCounter: return Self.countCharacters(text)
        case .lineCounter: return Self.processLines(text, removeEmpty: false)
        case .removeEmptyLines: return Self.processLines(text, removeEmpty: true)
        case .base64 where !decode:
            return (dataURL ? "data:text/plain;base64," : "") + Data(text.utf8).base64EncodedString()
        case .base64, .base64Decode:
            var body = text.trimmingCharacters(in: Self.jsWhitespace)
            if body.utf8.starts(with: "data:".utf8), let comma = body.utf8.firstIndex(of: 44), body.utf8.distance(from: body.utf8.startIndex, to: comma) > 5 {
                body = String(decoding: body.utf8[body.utf8.index(after: comma)...], as: UTF8.self)
            }
            let clean = String(body.unicodeScalars.filter { !Self.jsWhitespace.contains($0) })
            let bytes = Array(clean.utf8)
            let prefix = bytes.prefix { $0 != 61 }
            let padding = bytes.count - prefix.count
            guard bytes.count % 4 == 0, padding <= 2, bytes.suffix(padding).allSatisfy({ $0 == 61 }),
                  prefix.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 43 || $0 == 47 }),
                  let data = Data(base64Encoded: clean) else { throw Problem.base64 }
            // TextDecoder (the web tool) consumes a UTF-8 BOM and replaces invalid byte sequences.
            return String(decoding: data.starts(with: [0xef, 0xbb, 0xbf]) ? data.dropFirst(3) : data[...], as: UTF8.self)
        case .urlEncode:
            let allowed = Set(("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()" + (fullURI ? ";,/?:@&=+$#" : "")).utf8)
            let digits = Array("0123456789ABCDEF".utf8)
            var result = [UInt8]()
            result.reserveCapacity(text.utf8.count)
            for byte in text.utf8 {
                if allowed.contains(byte) { result.append(byte) }
                else { result += [37, digits[Int(byte >> 4)], digits[Int(byte & 15)]] }
            }
            return String(decoding: result, as: UTF8.self)
        case .urlDecode:
            let bytes = Array(text.utf8), reserved = Set(";,/?:@&=+$#".utf8)
            var output = [UInt8](), index = 0
            while index < bytes.count {
                guard bytes[index] == 37 else { output.append(bytes[index]); index += 1; continue }
                guard index + 2 < bytes.count,
                      let high = Self.nibble(bytes[index + 1]), let low = Self.nibble(bytes[index + 2]) else { throw Problem.percent }
                let value = high * 16 + low
                if fullURI && reserved.contains(value) { output += bytes[index...index + 2] } else { output.append(value) }
                index += 3
            }
            guard let decoded = String(bytes: output, encoding: .utf8) else { throw Problem.percent }
            return decoded
        case .htmlEntities:
            var result = [UInt8]()
            result.reserveCapacity(text.utf8.count)
            for byte in text.utf8 {
                switch byte {
                case 38: result.append(contentsOf: "&amp;".utf8)
                case 60: result.append(contentsOf: "&lt;".utf8)
                case 62: result.append(contentsOf: "&gt;".utf8)
                case 34: result.append(contentsOf: "&quot;".utf8)
                case 39: result.append(contentsOf: "&#39;".utf8)
                default: result.append(byte)
                }
            }
            return String(decoding: result, as: UTF8.self)
        }
    }
    // ECMAScript WhiteSpace + LineTerminator: BOM is whitespace; NEXT LINE is not.
    static let jsWhitespace: CharacterSet = {
        var chars = CharacterSet(charactersIn: "\u{9}\u{a}\u{b}\u{c}\u{d} \u{a0}\u{1680}\u{2028}\u{2029}\u{202f}\u{205f}\u{3000}\u{feff}")
        chars.insert(charactersIn: Unicode.Scalar(0x2000)!...Unicode.Scalar(0x200a)!)
        return chars
    }()
    private static func nibble(_ b: UInt8) -> UInt8? {
        switch b {
        case 48...57: return b - 48
        case 65...70: return b - 55
        case 97...102: return b - 87
        default: return nil
        }
    }
}
