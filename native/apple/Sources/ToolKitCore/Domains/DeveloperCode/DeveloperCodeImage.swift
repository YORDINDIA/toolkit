import Foundation
import CoreGraphics
import CoreText
import ImageIO
import Security
import UniformTypeIdentifiers

// MARK: - Random helpers

func dcSecureRandomBytes(_ count: Int) throws -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: count)
    guard count > 0 else { return bytes }
    let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
    if status == errSecSuccess { return bytes }
    // Fallback only if the system RNG is unavailable.
    var generator = SystemRandomNumberGenerator()
    return bytes.map { _ in UInt8.random(in: .min ... .max, using: &generator) }
}

func dcWebCount(_ input: ToolInput, _ key: String, _ fallback: Int) -> Int {
    let raw: Double
    if input.options.values[key] != nil {
        raw = input.options.double(key, default: Double(fallback))
    } else {
        raw = Double(fallback)
    }
    if raw == 0 { return fallback }
    return Int(raw)
}

// MARK: - UUID / Nano ID (web security uuid-generator)

func dcUUID(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let version = dcOptStr(input, "version", "v4")
    let count = Swift.max(1, Swift.min(500, dcWebCount(input, "howMany", 5)))
    var values: [String] = []
    for i in 0..<count {
        try await dcTick(progress, i, count, "Generating")
        var b = try dcSecureRandomBytes(16)
        if version == "v7" {
            let ms = UInt64(Date().timeIntervalSince1970 * 1000)
            b[0] = UInt8((ms >> 40) & 0xFF)
            b[1] = UInt8((ms >> 32) & 0xFF)
            b[2] = UInt8((ms >> 24) & 0xFF)
            b[3] = UInt8((ms >> 16) & 0xFF)
            b[4] = UInt8((ms >> 8) & 0xFF)
            b[5] = UInt8(ms & 0xFF)
            b[6] = (b[6] & 0x0F) | 0x70
        } else {
            b[6] = (b[6] & 0x0F) | 0x40
        }
        b[8] = (b[8] & 0x3F) | 0x80
        let h = b.map { String(format: "%02x", $0) }.joined()
        values.append("\(h.prefix(8))-\(h.dropFirst(8).prefix(4))-\(String(h.dropFirst(12).prefix(4)))"
            + "-\(String(h.dropFirst(16).prefix(4)))-\(String(h.dropFirst(20)))")
    }
    return dcTextOutput(values.joined(separator: "\n"),
                        metadata: ["count": .number(Double(count))])
}

func dcNanoID(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    let count = Swift.max(1, Swift.min(500, dcWebCount(input, "howMany", 5)))
    var length = dcWebCount(input, "length", 21)
    length = Swift.max(1, Swift.min(64, length))
    var alphabetOpt = dcOptStr(input, "alphabet", "")
    if alphabetOpt.isEmpty {
        alphabetOpt = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    }
    // Web pickChars dedupes the charset preserving order.
    var seen = Set<Character>()
    let alphabet = alphabetOpt.filter { seen.insert($0).inserted }
    if alphabet.isEmpty {
        throw dcInvalid(input.slug, "The alphabet must not be empty.")
    }
    let alphaChars = Array(alphabet)
    var values: [String] = []
    for n in 0..<count {
        try await dcTick(progress, n, count, "Generating")
        if alphaChars.count == 1 {
            values.append(String(repeating: alphaChars[0], count: length))
            continue
        }
        let maxValid = (256 / alphaChars.count) * alphaChars.count
        var id = ""
        while id.count < length {
            try await dcTick(progress, n, count, "Generating")
            let bytes = try dcSecureRandomBytes(Swift.max(16, (length - id.count) * 3))
            for byte in bytes {
                if Int(byte) >= maxValid { continue }
                id.append(alphaChars[Int(byte) % alphaChars.count])
                if id.count == length { break }
            }
        }
        values.append(id)
    }
    return dcTextOutput(values.joined(separator: "\n"),
                        metadata: ["count": .number(Double(count)), "length": .number(Double(length))])
}

// MARK: - Hex viewer

func dcHexDump(_ bytes: [UInt8], offset: Int, length: Int, slug: String,
               progress: ProgressSink) async throws -> String {
    let end = Swift.min(bytes.count, offset + length)
    var lines: [String] = []
    var i = offset
    while i < end {
        try await dcTick(progress, i - offset, Swift.max(1, end - offset), "Hex view")
        let chunk = bytes[i..<Swift.min(i + 16, end)]
        let bytesText = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
        let padded = bytesText + String(repeating: " ", count: Swift.max(0, 47 - bytesText.count))
        let ascii = chunk.map { b -> Character in
            (b >= 32 && b <= 126) ? Character(UnicodeScalar(b)) : "."
        }
        lines.append(String(format: "%08x", i) + "  " + padded + "  |" + String(ascii) + "|")
        i += 16
    }
    _ = slug
    return lines.joined(separator: "\n")
}

func dcHexViewer(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    var bytes: [UInt8]
    if let first = input.files.first {
        try dcCheckLimit(input.slug, nil)
        if first.data.count > dcTextLimit {
            throw EngineError.tooLarge(slug: input.slug, message: "Input exceeds the 10 MiB limit.")
        }
        bytes = [UInt8](first.data)
    } else if let text = input.text {
        try dcCheckLimit(input.slug, text)
        bytes = [UInt8](text.utf8)
    } else {
        throw dcInvalid(input.slug, "Drop a file to inspect.")
    }
    let offset = Swift.max(0, Int(dcRound(dcOptNum(input, "offset", 0))))
    var lengthRaw = Int(dcRound(dcOptNum(input, "length", 4096)))
    if lengthRaw == 0 { lengthRaw = 4096 }
    let length = Swift.max(16, Swift.min(1024 * 1024, lengthRaw))
    let dump = try await dcHexDump(bytes, offset: offset, length: length,
                                   slug: input.slug, progress: progress)
    return dcTextOutput(dump, metadata: [
        "bytes": .number(Double(bytes.count)),
        "offset": .number(Double(offset)),
        "length": .number(Double(length)),
    ])
}

// MARK: - Code / OG image (CoreGraphics + CoreText)

func dcCGColor(_ hex: String, fallback: DcRGB) -> CGColor {
    let c = dcParseColor(hex, fallback: "#000000")
    let rgb = hex.isEmpty ? fallback : c
    return CGColor(red: rgb.r / 255, green: rgb.g / 255, blue: rgb.b / 255, alpha: 1)
}

func dcHighlightTokens(_ line: String) -> [(String, DcRGB)] {
    let base = DcRGB(r: 0xD7, g: 0xDE, b: 0xE8)
    let pattern = "(//[^\\n]*|/\\*[\\s\\S]*?\\*\\*/|`[^`]*`|\"[^\"\\n]*\"|'[^'\\n]*'|\\b(?:const|let|var|function|return|if|else|for|while|class|new|import|export|from|async|await|type|interface|def|public|private)\\b|\\b\\d+(?:\\.\\d+)?\\b)"
    guard let re = try? NSRegularExpression(pattern: pattern) else { return [(line, base)] }
    var tokens: [(String, DcRGB)] = []
    var last = 0
    let ns = line as NSString
    for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
        if m.range.location > last {
            tokens.append((ns.substring(with: NSRange(location: last, length: m.range.location - last)), base))
        }
        let value = ns.substring(with: m.range)
        let color: DcRGB
        if value.hasPrefix("//") || value.hasPrefix("/*") {
            color = DcRGB(r: 0x7D, g: 0x8B, b: 0x9C)
        } else if value.hasPrefix("\"") || value.hasPrefix("'") || value.hasPrefix("`") {
            color = DcRGB(r: 0xA5, g: 0xD6, b: 0xA7)
        } else if let f = value.first, f >= "0" && f <= "9" {
            color = DcRGB(r: 0xFF, g: 0xB8, b: 0x6C)
        } else {
            color = DcRGB(r: 0x7D, g: 0xC4, b: 0xE8)
        }
        tokens.append((value, color))
        last = m.range.location + m.range.length
    }
    if last < ns.length {
        tokens.append((ns.substring(from: last), base))
    }
    if tokens.isEmpty { tokens.append((line, base)) }
    return tokens
}

func dcCodeImage(_ input: ToolInput, og: Bool) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    var codeText = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if codeText.isEmpty {
        codeText = dcOptStr(input, "code", "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if codeText.isEmpty {
        throw dcInvalid(input.slug, "Paste code or text to render as an image.")
    }
    func optDim(_ key: String, _ fallback: Double, _ lo: Double, _ hi: Double) -> Double {
        let raw = input.options.values[key] != nil
            ? input.options.double(key, default: fallback) : fallback
        return dcClampNum(raw, fallback: fallback, min: lo, max: hi)
    }
    let width = Int(dcRound(optDim("width", og ? 1200 : 900, 320, 4096)))
    let height = Int(dcRound(optDim("height", og ? 630 : 480, 200, 4096)))
    let padding = optDim("padding", og ? 72 : 40, 12, 200)
    let fontSize = optDim("fontSize", og ? 34 : 18, 9, 64)
    let lineHeight = fontSize * 1.5
    let backgroundHex = input.options.values["background"] != nil
        ? dcOptStr(input, "background", "#111820") : "#111820"
    let accentHex = input.options.values["accent"] != nil
        ? dcOptStr(input, "accent", "#ff8a5b") : "#ff8a5b"

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw EngineError.ioFailure(message: "Could not create an image context.")
    }
    // Background (y grows upward in a raw CGContext: (0,0) is bottom-left).
    ctx.setFillColor(dcCGColor(backgroundHex, fallback: DcRGB(r: 0x11, g: 0x18, b: 0x20)))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // Accent bar on the left edge.
    let accentWidth = CGFloat(Swift.max(4, width / 100))
    ctx.setFillColor(dcCGColor(accentHex, fallback: DcRGB(r: 0xFF, g: 0x8A, b: 0x5B)))
    ctx.fill(CGRect(x: 0, y: 0, width: accentWidth, height: CGFloat(height)))

    func drawLine(_ text: String, font: CTFont, color: DcRGB, x: CGFloat, baselineY: CGFloat) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key:
                CGColor(red: color.r / 255, green: color.g / 255, blue: color.b / 255, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        ctx.textPosition = CGPoint(x: x, y: baselineY)
        CTLineDraw(line, ctx)
        var advance: CGFloat = 0
        CTLineGetTypographicBounds(line, &advance, nil, nil)
        return advance
    }

    let monoFont = CTFontCreateWithName("Menlo" as CFString, CGFloat(fontSize), nil)
    let boldFont = CTFontCreateWithName("Helvetica-Bold" as CFString, CGFloat(fontSize * 1.6), nil)
    let title = dcOptStr(input, "title", "").trimmingCharacters(in: .whitespaces)
    let lines = codeText.components(separatedBy: "\n").map {
        $0.hasSuffix("\r") ? String($0.dropLast()) : $0
    }
    var topY = CGFloat(height) - CGFloat(padding) // baseline offset tracking from top
    if !title.isEmpty {
        _ = drawLine(title, font: boldFont, color: DcRGB(r: 0xF4, g: 0xF7, b: 0xFA),
                     x: CGFloat(padding), baselineY: topY - CGFloat(fontSize * 1.6))
        topY -= CGFloat(fontSize * 2.4)
    }
    let bottomLimit = CGFloat(padding)
    let maxLines = Swift.max(1, Int((topY - bottomLimit) / CGFloat(lineHeight)))
    let visible = Swift.min(lines.count, maxLines)
    for index in 0..<visible {
        if Task.isCancelled { throw EngineError.cancelled }
        var x = CGFloat(padding)
        let baseline = topY - CGFloat(Double(index + 1) * lineHeight) + (CGFloat(lineHeight) - CGFloat(fontSize)) / 2
        for (tokenText, tokenColor) in dcHighlightTokens(lines[index]) {
            if x > CGFloat(width) - CGFloat(padding) { break }
            let w = drawLine(tokenText, font: monoFont, color: tokenColor, x: x, baselineY: baseline)
            x += w
            if x > CGFloat(width) - CGFloat(padding) { break }
        }
    }
    if lines.count > maxLines {
        let baseline = Swift.max(bottomLimit, topY - CGFloat(Double(maxLines + 1) * lineHeight))
        _ = drawLine("… \(lines.count - maxLines) more line(s)", font: monoFont,
                     color: DcRGB(r: 0x8B, g: 0x98, b: 0xA8), x: CGFloat(padding), baselineY: baseline)
    }
    guard let cgImage = ctx.makeImage() else {
        throw EngineError.ioFailure(message: "Could not render the image.")
    }
    let pngData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil) else {
        throw EngineError.ioFailure(message: "Could not encode the image as PNG.")
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw EngineError.ioFailure(message: "Could not encode the image as PNG.")
    }
    let data = Data(pngData)
    let name = og ? "og-image.png" : "code-image.png"
    let file = NamedBytes(name: name, data: data, typeIdentifier: UTType.png.identifier)
    return ToolOutput(
        text: nil,
        preview: PreviewPayload(kind: .image, data: data, mime: "image/png",
                                width: width, height: height, caption: "\(width)×\(height)"),
        files: [file],
        metadata: [
            "width": .number(Double(width)), "height": .number(Double(height)),
            "source": .string(og ? "og" : "code"), "lines": .number(Double(lines.count)),
            "fontSize": .number(fontSize),
        ])
}
