import Foundation

enum TMFancy {
    static let styleOrder = [
        "bold", "italic", "script", "bold-script", "sans", "monospace",
        "double", "bubble", "square", "small-caps", "upside", "strike",
    ]

    static let slugStyles: [String: String] = [
        "bold-text-generator": "bold",
        "italic-text-generator": "italic",
        "cursive-text-generator": "script",
        "strikethrough-text": "strike",
        "upside-down-text": "upside",
        "small-caps-text": "small-caps",
        "bubble-text": "bubble",
    ]

    static func isKnownStyle(_ style: String) -> Bool { styleOrder.contains(style) }

    static func apply(_ text: String, style: String) -> String {
        switch style {
        case "upside":
            var scalars: [UnicodeScalar] = []
            scalars.reserveCapacity(text.unicodeScalars.count)
            for scalar in text.unicodeScalars {
                if let replacement = TMFancyMaps.upsideDown[scalar] {
                    scalars.append(contentsOf: replacement.unicodeScalars)
                } else {
                    scalars.append(scalar)
                }
            }
            return String(String.UnicodeScalarView(scalars.reversed()))
        case "strike":
            let scalars = Array(text.unicodeScalars)
            if scalars.isEmpty { return "" }
            var out = ""
            for (index, scalar) in scalars.enumerated() {
                out.unicodeScalars.append(scalar)
                if index < scalars.count - 1 {
                    out.unicodeScalars.append(UnicodeScalar(0x0336)!)
                }
            }
            return out
        default:
            guard let table = TMFancyMaps.styles[style] else { return text }
            var out = ""
            out.reserveCapacity(text.count)
            for scalar in text.unicodeScalars {
                if let replacement = table[scalar] {
                    out += replacement
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
            return out
        }
    }

    /// Literal port of web toPlainFancy, including its probe-alignment quirks:
    /// styles are probed against LATIN positionally (upside reverses, strike
    /// interleaves combining marks), and out-of-range entries are recorded
    /// as present-but-undefined, which drops those characters.
    static func toPlain(_ text: String) -> String {
        var reverse: [UnicodeScalar: UnicodeScalar?] = [:]
        let latin = TMFancyMaps.latin
        for style in styleOrder {
            let probe = Array(apply(String(String.UnicodeScalarView(latin)), style: style).unicodeScalars)
            for i in probe.indices {
                let mapped = probe[i]
                let latinScalar: UnicodeScalar? = i < latin.count ? latin[i] : nil
                if UnicodeScalar?(mapped) != latinScalar, !reverse.keys.contains(mapped) {
                    reverse[mapped] = latinScalar
                }
            }
        }
        for (value, key) in TMFancyMaps.upsideDown where !reverse.keys.contains(value) {
            reverse[value] = key.unicodeScalars.first
        }
        var out = ""
        for ch in text.unicodeScalars {
            if reverse.keys.contains(ch) {
                if let mapped = reverse[ch] ?? nil {
                    out.unicodeScalars.append(mapped)
                }
                continue
            }
            let decomposed = String(ch).decomposedStringWithCanonicalMapping
            var kept = ""
            for scalar in decomposed.unicodeScalars {
                let v = scalar.value
                if !(v >= 0x0300 && v < 0x0370) && v != 0x0336 {
                    kept.unicodeScalars.append(scalar)
                }
            }
            if kept.isEmpty {
                out.unicodeScalars.append(ch)
            } else {
                out += kept
            }
        }
        return out
    }
}
