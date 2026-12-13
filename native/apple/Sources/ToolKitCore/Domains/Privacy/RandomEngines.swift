import Foundation

enum RandomCharsets {
    static let lowercase = "abcdefghijklmnopqrstuvwxyz"
    static let uppercase = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    static let digits = "0123456789"
    static let symbols = "!@#$%^&*()-_=+[]{};:,.?/"
    static let url = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    static let ambiguous = "0O1lI|`'\""

    // Mirrors the curated list in the web `helpers/random.ts` (108 entries, one duplicate).
    static let words = [
        "amber", "anchor", "apple", "arctic", "badge", "basil", "beacon", "birch", "bloom", "brave",
        "brick", "bridge", "bright", "brook", "candle", "cedar", "cliff", "cloud", "coral", "crane",
        "crisp", "dawn", "delta", "dolphin", "drift", "eagle", "ember", "fern", "frost", "garden",
        "glade", "harbor", "hazel", "heron", "island", "ivory", "jade", "juniper", "kite", "lagoon",
        "lantern", "larch", "maple", "marble", "meadow", "mint", "mosaic", "mountain", "nectar", "nimbus",
        "oak", "olive", "orchid", "otter", "pebble", "pepper", "pine", "plateau", "plum", "quartz",
        "quiet", "raven", "reef", "river", "robe", "rose", "sage", "sand", "silver", "sky",
        "slate", "solar", "spruce", "stellar", "stone", "storm", "summit", "sunset", "thistle", "tidal",
        "topaz", "willow", "winter", "zephyr", "zinc", "cobalt", "dusk", "echo", "flint", "grove",
        "hollow", "indigo", "jasmine", "kelp", "lunar", "moss", "north", "onyx", "prairie", "quill",
        "ridge", "saffron", "thicket", "umber", "velvet", "walnut", "willow", "yarrow",
    ]
}

enum RandomSupport {
    static func entropyBits(length: Int, pool: Int) -> Double {
        guard pool > 0 else { return 0 }
        return (Double(length) * log2(Double(pool)) * 10).rounded() / 10
    }

    static func strengthLabel(bits: Double) -> String {
        if bits < 40 { return "Weak" }
        if bits < 60 { return "Fair" }
        if bits < 80 { return "Strong" }
        return "Very strong"
    }

    static func generatePassword(length: Int, lower: Bool, upper: Bool, digits: Bool, symbols: Bool,
                                 avoidAmbiguous: Bool, custom: String, slug: String) throws -> String {
        var charset = ""
        if lower { charset += RandomCharsets.lowercase }
        if upper { charset += RandomCharsets.uppercase }
        if digits { charset += RandomCharsets.digits }
        if symbols { charset += RandomCharsets.symbols }
        charset += custom
        guard !charset.isEmpty else {
            throw EngineError.invalidInput(slug: slug, message: "Select at least one character set.")
        }
        if avoidAmbiguous {
            charset = charset.filter { !RandomCharsets.ambiguous.contains($0) }
        }
        let length = max(4, min(256, length))
        var chars = Array(PrivacyRandom.pickChars(length: length, charset: charset))
        func filtered(_ set: String) -> [Character] {
            var cs = Array(set)
            if avoidAmbiguous { cs = cs.filter { !RandomCharsets.ambiguous.contains($0) } }
            return cs
        }
        var classes: [[Character]] = []
        if lower { classes.append(filtered(RandomCharsets.lowercase)) }
        if upper { classes.append(filtered(RandomCharsets.uppercase)) }
        if digits { classes.append(filtered(RandomCharsets.digits)) }
        if symbols { classes.append(filtered(RandomCharsets.symbols)) }
        if length >= classes.count {
            for (i, set) in classes.enumerated() where !set.isEmpty {
                if !chars.contains(where: { set.contains($0) }) {
                    chars[i] = set[PrivacyRandom.index(set.count)]
                }
            }
            chars = shuffled(chars)
        }
        return String(chars)
    }

    static func shuffled(_ chars: [Character]) -> [Character] {
        var chars = chars
        guard chars.count > 1 else { return chars }
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let j = PrivacyRandom.index(i + 1)
            chars.swapAt(i, j)
        }
        return chars
    }

    static func generatePassphrase(words: Int, separator: String, capitalize: Bool, digit: Bool) -> String {
        let count = max(2, min(20, words))
        let chosen = (0..<count).map { _ -> String in
            var word = RandomCharsets.words[PrivacyRandom.index(RandomCharsets.words.count)]
            if capitalize, let first = word.first {
                word = first.uppercased() + word.dropFirst()
            }
            if digit { word += String(PrivacyRandom.index(10)) }
            return word
        }
        return chosen.joined(separator: separator)
    }
}

public struct RandomGeneratorEngine: ToolEngine {
    public init() {}

    func mode(for input: ToolInput) -> String {
        let fromOption = input.options.string("mode")
        if !fromOption.isEmpty { return fromOption }
        switch input.slug {
        case "pin-generator": return "pin"
        case "random-hex": return "hex"
        case "random-base64": return "base64"
        case "random-string": return "string"
        case "secret-generator": return "secret"
        case "passphrase-generator": return "passphrase"
        default: return "password"
        }
    }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let slug = input.slug
        let mode = mode(for: input)
        let count = max(1, min(50, input.options.int("howMany", default: 1)))
        if progress.isCancelled { throw EngineError.cancelled }

        func finish(_ values: [String], bits: Double, extra: [String: MetadataValue] = [:]) -> ToolOutput {
            var metadata: [String: MetadataValue] = [
                "count": .number(Double(values.count)),
                "mode": .string(mode),
                "entropyBits": .number(bits),
                "strength": .string(RandomSupport.strengthLabel(bits: bits)),
            ]
            for (k, v) in extra { metadata[k] = v }
            let text = values.joined(separator: "\n")
            return ToolOutput(text: text, preview: .text(text), metadata: metadata,
                              notice: mode == "password" ? "Values are generated with a secure random source and rejection sampling. Nothing is stored or uploaded." : nil)
        }

        switch mode {
        case "passphrase":
            let words = max(2, min(20, input.options.int("words", default: 4)))
            let separator = input.options.string("separator", default: "-")
            let values = (0..<count).map { _ in
                RandomSupport.generatePassphrase(words: words, separator: separator,
                                                   capitalize: input.options.bool("capitalize"),
                                                   digit: input.options.bool("addDigit"))
            }
            return finish(values, bits: RandomSupport.entropyBits(length: words, pool: 100),
                          extra: ["words": .number(Double(words))])

        case "pin":
            let length = max(3, min(16, input.options.int("length", default: 6)))
            let values = (0..<count).map { _ in PrivacyRandom.pickChars(length: length, charset: RandomCharsets.digits) }
            return finish(values, bits: RandomSupport.entropyBits(length: length, pool: 10))

        case "hex", "secret", "base64", "string":
            let numberOfBytes = max(1, min(128, input.options.int("bytes", default: 32)))
            let values = (0..<count).map { _ -> String in
                switch mode {
                case "hex":
                    return PrivacyRandom.bytes(numberOfBytes).privacyHex
                case "base64":
                    return Data.base64URL(PrivacyRandom.bytes(numberOfBytes))
                case "secret":
                    let raw = PrivacyRandom.bytes(numberOfBytes)
                    return input.options.string("encoding", default: "base64url") == "hex" ? raw.privacyHex : Data.base64URL(raw)
                default:
                    let requested = input.options.int("length", default: 0)
                    let length = max(8, requested != 0 ? requested : numberOfBytes * 2)
                    let charsetOpt = input.options.string("charset")
                    return PrivacyRandom.pickChars(length: length, charset: charsetOpt.isEmpty ? RandomCharsets.url : charsetOpt)
                }
            }
            let bits = mode == "hex"
                ? RandomSupport.entropyBits(length: numberOfBytes * 2, pool: 16)
                : RandomSupport.entropyBits(length: numberOfBytes, pool: 256)
            return finish(values, bits: bits, extra: ["bytes": .number(Double(numberOfBytes))])

        default:
            let length = max(4, min(256, input.options.int("length", default: 20)))
            let lower = input.options.bool("lower", default: true)
            let upper = input.options.bool("upper", default: true)
            let digits = input.options.bool("digits", default: true)
            let symbols = input.options.bool("symbols")
            let pool = (lower ? 26 : 0) + (upper ? 26 : 0) + (digits ? 10 : 0) + (symbols ? 28 : 0)
            let values = try (0..<count).map { _ in
                try RandomSupport.generatePassword(
                    length: length, lower: lower, upper: upper, digits: digits, symbols: symbols,
                    avoidAmbiguous: input.options.bool("avoidAmbiguous"),
                    custom: input.options.string("customCharset"), slug: slug)
            }
            return finish(values, bits: RandomSupport.entropyBits(length: length, pool: pool))
        }
    }
}
