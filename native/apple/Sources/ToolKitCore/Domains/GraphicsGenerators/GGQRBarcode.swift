import Foundation
import CoreGraphics
import CoreImage
import ImageIO

// MARK: - QR (CIQRCodeGenerator matrix -> PNG / SVG)

func ggQRMatrix(payload: String, ec: String, slug: String) throws -> [[Bool]] {
    guard !payload.isEmpty else { throw ggInvalid(slug, "Enter text or a URL to encode.") }
    guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
        throw EngineError.unsupported(slug: slug, reason: "codec: CIQRCodeGenerator is unavailable on this platform.")
    }
    filter.setValue(Data(payload.utf8), forKey: "inputMessage")
    let level = ["L", "M", "Q", "H"].contains(ec.uppercased()) ? ec.uppercased() : "M"
    filter.setValue(level, forKey: "inputCorrectionLevel")
    guard let out = filter.outputImage else { throw EngineError.ioFailure(message: "QR generation failed.") }
    let extent = out.extent
    let n = Int(extent.width.rounded())
    // Render at 1pt/module and sample centre of each module.
    let ctx = CIContext(options: nil)
    guard let cg = ctx.createCGImage(out, from: extent) else { throw EngineError.ioFailure(message: "QR generation failed.") }
    let (bytes, w, h) = try ggPixels(cg)
    _ = (w, h)
    var matrix: [[Bool]] = []
    for row in 0..<n {
        var line: [Bool] = []
        for col in 0..<n {
            // cg pixel buffer row 0 = top; CIImage origin bottom-left, createCGImage flips so row0 top = last module row.
            let px = col < w ? col : 0
            let py = row < h ? row : 0
            let idx = (py * w + px) * 4
            let dark = idx + 2 < bytes.count ? bytes[idx] < 128 : false
            line.append(dark)
        }
        matrix.append(line)
    }
    // NOTE: CIQRCodeGenerator output includes quiet zone? No — extent is modules only. Row order top-first as sampled.
    return matrix
}

func ggQRImage(matrix: [[Bool]], size: Int) throws -> CGImage {
    let n = matrix.count
    let margin = 2
    let total = n + margin * 2
    let outSize = max(64, min(2048, size))
    let px = outSize
    let module = CGFloat(px) / CGFloat(total)
    let ctx = try ggMakeContext(px, px)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    for r in 0..<n {
        for c in 0..<n where matrix[r][c] {
            let x = CGFloat(c + margin) * module
            let yTop = CGFloat(r + margin) * module
            ggFillTop(ctx, CGColor(red: 0, green: 0, blue: 0, alpha: 1), x: x, yTop: yTop, w: module, h: module, canvasH: CGFloat(px))
        }
    }
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "QR render failed.") }
    return img
}

func ggQRSVG(matrix: [[Bool]]) -> String {
    let n = matrix.count
    let margin = 2
    let total = n + margin * 2
    var d = ""
    for r in 0..<n {
        for c in 0..<n where matrix[r][c] {
            d += "M\(c + margin),\(r + margin)h1v1h-1z"
        }
    }
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(total)\" height=\"\(total)\" viewBox=\"0 0 \(total) \(total)\"><rect width=\"100%\" height=\"100%\" fill=\"#ffffff\"/><path d=\"\(d)\" fill=\"#000000\"/></svg>"
}

func ggWifiPayload(ssid: String, password: String, encryption: String = "WPA", hidden: Bool = false) -> String {
    func esc(_ v: String) -> String { v.replacingOccurrences(of: "([\\\\;,:\"])", with: "\\$1", options: .regularExpression) }
    return "WIFI:T:\(esc(encryption));S:\(esc(ssid));P:\(esc(password));H:\(hidden ? "true" : "false");;"
}
func ggVCardPayload(fields: [String: String]) -> String {
    let name = fields["name"] ?? ""
    let names = name.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    let first = names.first ?? ""
    let last = names.dropFirst().joined(separator: " ")
    var lines = ["BEGIN:VCARD", "VERSION:3.0", "N:\(last);\(first);;;", "FN:\(name)"]
    if let v = fields["organization"], !v.isEmpty { lines.append("ORG:\(v)") }
    if let v = fields["title"], !v.isEmpty { lines.append("TITLE:\(v)") }
    if let v = fields["phone"], !v.isEmpty { lines.append("TEL;TYPE=CELL:\(v)") }
    if let v = fields["email"], !v.isEmpty { lines.append("EMAIL:\(v)") }
    if let v = fields["url"], !v.isEmpty { lines.append("URL:\(v)") }
    if let v = fields["address"], !v.isEmpty { lines.append("ADR:;;\(v);;;;") }
    lines.append("END:VCARD")
    return lines.joined(separator: "\r\n")
}

struct GGQRGeneratorEngine: ToolEngine {
    let slug = "qr-generator"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let kind = ggStr(o, "kind", "")
        if kind == "wifi-qr" { return try await GGWifiQREngine().run(input, progress: progress) }
        if kind == "vcard-qr" { return try await GGVCardQREngine().run(input, progress: progress) }
        let text = (input.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? (input.text ?? "") : ggStr(o, "text", "")
        let mode = ggStr(o, "mode", "text")
        var payload = text
        if mode == "wifi" {
            payload = ggWifiPayload(ssid: ggStr(o, "ssid"), password: ggStr(o, "password"), encryption: ggStr(o, "encryption", "WPA"), hidden: ggBool(o, "hidden"))
        } else if mode == "vcard" {
            let lines = ["BEGIN:VCARD", "VERSION:3.0", "FN:\(ggStr(o, "name"))", "ORG:\(ggStr(o, "organization"))", "TEL:\(ggStr(o, "phone"))", "EMAIL:\(ggStr(o, "email"))", "URL:\(ggStr(o, "url"))", "END:VCARD"]
            payload = lines.filter { !$0.hasSuffix(":") }.joined(separator: "\r\n")
        }
        return try ggEmitQR(payload: payload, options: o, slug: slug, defaultName: "qr-code")
    }
}

func ggEmitQR(payload: String, options o: OptionBag, slug: String, defaultName: String) throws -> ToolOutput {
    let format = ggStr(o, "format", "png")
    let size = Int(ggNum(o, "size", 512))
    let ec = ggStr(o, "errorCorrection", "M")
    let matrix = try ggQRMatrix(payload: payload, ec: ec, slug: slug)
    if format == "svg" {
        let svg = ggQRSVG(matrix: matrix)
        let data = Data(svg.utf8)
        return ToolOutput(text: payload, preview: PreviewPayload(kind: .image, data: data, mime: "image/svg+xml", caption: "SVG QR code"),
                          files: [NamedBytes(name: "\(defaultName).svg", data: data, typeIdentifier: "image/svg+xml")],
                          metadata: ["format": .string("svg"), "payloadLength": .number(Double(payload.utf8.count)), "modules": .number(Double(matrix.count))])
    }
    let img = try ggQRImage(matrix: matrix, size: size)
    var out = try ggImageOutput(slug: slug, image: img, name: "\(defaultName).png", text: payload, metadata: ["format": .string("png"), "payloadLength": .number(Double(payload.utf8.count)), "modules": .number(Double(matrix.count))])
    out.preview = PreviewPayload(kind: .image, data: out.preview?.data, mime: "image/png", width: img.width, height: img.height, caption: "PNG QR code")
    return out
}

struct GGWifiQREngine: ToolEngine {
    let slug = "wifi-qr"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let payload = ggWifiPayload(ssid: ggStr(o, "ssid"), password: ggStr(o, "password"), encryption: ggStr(o, "encryption", "WPA"), hidden: ggBool(o, "hidden"))
        // Web wifi-qr always writes PNG file (SVG carried in html).
        var oo = o; oo.set("format", .string("png")); oo.set("errorCorrection", .string("M"))
        var out = try ggEmitQR(payload: payload, options: oo, slug: slug, defaultName: "wifi-qr")
        out.metadata["ssid"] = .string(ggStr(o, "ssid")); out.metadata["encryption"] = .string(ggStr(o, "encryption", "WPA"))
        return out
    }
}
struct GGVCardQREngine: ToolEngine {
    let slug = "vcard-qr"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        var fields: [String: String] = [:]
        for k in ["name", "organization", "title", "phone", "email", "url", "address"] { fields[k] = ggStr(o, k) }
        let payload = ggVCardPayload(fields: fields)
        var out = try ggEmitQR(payload: payload, options: o, slug: slug, defaultName: "contact")
        out.metadata["name"] = .string(fields["name"] ?? ""); out.metadata["format"] = .string(ggStr(o, "format", "png"))
        return out
    }
}

// MARK: - Barcodes

// EAN/UPC L-cover patterns (7 modules). G = reverse(complement(L)); R = complement(L).
let ggEAN_L = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
func ggComplement(_ s: String) -> String { String(s.map { $0 == "0" ? "1" : "0" }) }
func ggReversed(_ s: String) -> String { String(s.reversed()) }
func ggEAN_R(_ d: Int) -> String { ggComplement(ggEAN_L[d]) }
func ggEAN_G(_ d: Int) -> String { ggReversed(ggComplement(ggEAN_L[d])) }

func ggEAN13CheckDigit(_ partial: String) throws -> String {
    let digits = partial.filter { $0.isNumber }
    guard digits.count == 12 else { throw EngineError.invalidInput(slug: "", message: "EAN-13 needs 12 digits before the check digit.") }
    var sum = 0
    for (i, ch) in digits.enumerated() { sum += (Int(String(ch)) ?? 0) * (i % 2 == 0 ? 1 : 3) }
    return String((10 - (sum % 10)) % 10)
}
func ggUPCACheckDigit(_ partial: String) throws -> String {
    let digits = partial.filter { $0.isNumber }
    guard digits.count == 11 else { throw EngineError.invalidInput(slug: "", message: "UPC-A needs 11 digits before the check digit.") }
    var sum = 0
    for (i, ch) in digits.enumerated() { sum += (Int(String(ch)) ?? 0) * (i % 2 == 0 ? 3 : 1) }
    return String((10 - (sum % 10)) % 10)
}
func ggEAN8CheckDigit(_ partial7: String) -> String {
    let d = partial7.compactMap { Int(String($0)) }
    var sum = 0
    for (i, v) in d.enumerated() { sum += v * (i % 2 == 0 ? 3 : 1) }
    return String((10 - (sum % 10)) % 10)
}

func ggDigitsOnly(_ s: String) -> String { s.filter { $0.isNumber } }

func ggEAN13Modules(_ full13: String) -> String {
    let d = full13.compactMap { Int(String($0)) }
    let parity = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]
    var s = "101"
    for i in 1...6 {
        let p = parity[d[0]]
        let pc = p[p.index(p.startIndex, offsetBy: i - 1)]
        s += pc == "L" ? ggEAN_L[d[i]] : ggEAN_G(d[i])
    }
    s += "01010"
    for i in 7...12 { s += ggEAN_R(d[i]) }
    s += "101"
    return s
}
func ggUPCAModules(_ full12: String) -> String {
    let d = full12.compactMap { Int(String($0)) }
    var s = "101"
    for i in 0...5 { s += ggEAN_L[d[i]] }
    s += "01010"
    for i in 6...11 { s += ggEAN_R(d[i]) }
    s += "101"
    return s
}
func ggEAN8Modules(_ full8: String) -> String {
    let d = full8.compactMap { Int(String($0)) }
    var s = "101"
    for i in 0...3 { s += ggEAN_L[d[i]] }
    s += "01010"
    for i in 4...7 { s += ggEAN_R(d[i]) }
    s += "101"
    return s
}

// Code39 patterns: 9 elements (bar/space alternating, n=narrow w=wide), 3 wide each.
let ggCode39Table: [Character: String] = [
    "0": "nnnwwnwnn", "1": "wnnwnnnnw", "2": "nnwwnnnnw", "3": "wnwwnnnnn",
    "4": "nnnwwnnnw", "5": "wnnwwnnnn", "6": "nnwwwnnnn", "7": "nnnwnnwnw",
    "8": "wnnwnnwnn", "9": "nnwwnnwnn",
    "A": "wnnnnwnnw", "B": "nnwnnwnnw", "C": "wnwnnwnnn", "D": "nnnnwwnnw",
    "E": "wnnnwwnnn", "F": "nnwnwwnnn", "G": "nnnnnwwnw", "H": "wnnnnwwnn",
    "I": "nnwnnwwnn", "J": "nnnnwwwnn",
    "K": "wnnnnnnww", "L": "nnwnnnnww", "M": "wnwnnnnwn", "N": "nnnnwnnww",
    "O": "wnnnwnnwn", "P": "nnwnwnnwn", "Q": "nnnnnnwww", "R": "wnnnnnwwn",
    "S": "nnwnnnwwn", "T": "nnnnwnwwn",
    "U": "wwnnnnnnw", "V": "nwwnnnnnw", "W": "wwwnnnnnn", "X": "nwnnwnnnw",
    "Y": "wwnnwnnnn", "Z": "nwwnnwnnnn",
    "-": "nwnnnwnnw", ".": "wwnnnnwnn", " ": "nwwnnwnnn", "*": "nwnnwnwnn",
    "$": "nwnwnwnnn", "/": "nwnwnnnwn", "+": "nwnnnwnwn", "%": "nnnwnwnwn",
]
struct GGBarRun { var black: Bool; var widthModules: Double }
func ggCode39Runs(_ text: String) throws -> [GGBarRun] {
    var runs: [GGBarRun] = []
    let chars = Array("*" + text.uppercased() + "*")
    for (idx, ch) in chars.enumerated() {
        guard let pat = ggCode39Table[ch] else {
            throw EngineError.invalidInput(slug: "", message: "Character \"\(ch)\" cannot be encoded in Code 39.")
        }
        if idx > 0 { runs.append(GGBarRun(black: false, widthModules: 1)) }
        for (ei, e) in pat.enumerated() {
            runs.append(GGBarRun(black: ei % 2 == 0, widthModules: e == "w" ? 3 : 1))
        }
    }
    return runs
}
// ITF digit patterns: positions of the two wide elements among 5.
let ggITFPatterns: [[Bool]] = [
    [false, false, true, true, false],  // 0 nnwwn
    [true, false, false, false, true],  // 1 wnnnw
    [false, true, false, false, true],  // 2 nwnnw
    [true, true, false, false, false],  // 3 wwnnn
    [false, false, true, false, true],  // 4 nnwnw
    [true, false, true, false, false],  // 5 wnwnn
    [false, true, true, false, false],  // 6 nwwnn (Vision-verified: 01010 is digit 9)
    [false, false, false, true, true],  // 7 nnnww
    [true, false, false, true, false],  // 8 wnnwn
    [false, true, false, true, false],  // 9 nwnwn
]
func ggITF14CheckDigit(_ first13: String) -> String {
    let d = first13.compactMap { Int(String($0)) }
    var sum = 0
    for (i, v) in d.reversed().enumerated() { sum += v * (i % 2 == 0 ? 3 : 1) }
    return String((10 - (sum % 10)) % 10)
}
func ggITF14Runs(_ full14: String) -> [GGBarRun] {
    let d = full14.compactMap { Int(String($0)) }
    var runs: [GGBarRun] = [GGBarRun(black: true, widthModules: 1), GGBarRun(black: false, widthModules: 1), GGBarRun(black: true, widthModules: 1), GGBarRun(black: false, widthModules: 1)]
    var i = 0
    while i + 1 < d.count {
        let barPat = ggITFPatterns[d[i]], spacePat = ggITFPatterns[d[i + 1]]
        for e in 0..<5 {
            runs.append(GGBarRun(black: true, widthModules: barPat[e] ? 2 : 1))
            runs.append(GGBarRun(black: false, widthModules: spacePat[e] ? 2 : 1))
        }
        i += 2
    }
    runs.append(GGBarRun(black: true, widthModules: 2)); runs.append(GGBarRun(black: false, widthModules: 1)); runs.append(GGBarRun(black: true, widthModules: 1))
    return runs
}

func ggRenderRuns(_ runs: [GGBarRun], displayText: String, slug: String, scale: Double, heightOpt: Double, includeText: Bool, quietModules: Double) throws -> CGImage {
    let modPx = max(2, Int(ggRoundHalfUp(scale)) * 2)
    let totalModules = runs.reduce(0.0) { $0 + $1.widthModules } + quietModules * 2
    let barH = max(20, Int(ggRoundHalfUp(heightOpt)) * modPx)
    let textH = includeText ? modPx * 6 : 0
    let W = Int(ggRoundHalfUp(totalModules)) * modPx
    let H = barH + textH
    let ctx = try ggMakeContext(W, H)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    var x = quietModules * Double(modPx)
    for run in runs {
        let wpx = run.widthModules * Double(modPx)
        if run.black {
            ggFillTop(ctx, CGColor(red: 0, green: 0, blue: 0, alpha: 1), x: CGFloat(x), yTop: 0, w: CGFloat(wpx), h: CGFloat(barH), canvasH: CGFloat(H))
        }
        x += wpx
    }
    if includeText && !displayText.isEmpty {
        let fontSize = CGFloat(modPx * 4)
        let font = ggFont(size: fontSize, bold: false)
        let baseline = CGFloat(barH) - fontSize * 0.2 // from bottom: text sits below bars (top-origin barH..H)
        // baseline (bottom-origin) = H - (barH + fontSize) + small
        let bl = CGFloat(H) - CGFloat(barH) - fontSize + fontSize * 0.25
        _ = baseline
        ggDrawLine(ctx, displayText, font: font, color: CGColor(red: 0, green: 0, blue: 0, alpha: 1), x: CGFloat(W) / 2, baselineY: bl, align: "center")
    }
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Barcode render failed.") }
    return img
}

func ggBarcodeImage(slug: String, valueRaw: String, symbologyRaw: String, scale: Double, heightOpt: Double, includeText: Bool) throws -> (image: CGImage, value: String, bcid: String) {
    let bcid = symbologyRaw.lowercased()
    func modulesToRuns(_ bits: String) -> [GGBarRun] {
        bits.map { GGBarRun(black: $0 == "1", widthModules: 1) }
    }
    switch bcid {
    case "code128", "gs1-128":
        guard !valueRaw.isEmpty else { throw ggInvalid(slug, "Enter the barcode value.") }
        guard let f = CIFilter(name: "CICode128BarcodeGenerator") else {
            throw EngineError.unsupported(slug: slug, reason: "codec: CICode128BarcodeGenerator is unavailable on this platform.")
        }
        f.setValue(Data(valueRaw.utf8), forKey: "inputMessage")
        guard let out = f.outputImage else { throw ggInvalid(slug, "Value cannot be encoded as Code 128.") }
        let modPx = max(2, Int(ggRoundHalfUp(scale)) * 2)
        let quiet = CGFloat(modPx * 10)
        let textH = includeText ? CGFloat(modPx * 6) : 0
        let barH = CGFloat(max(20, Int(ggRoundHalfUp(heightOpt)) * modPx))
        let W = Int(ceil(out.extent.width)) * modPx + Int(quiet) * 2
        let H = Int(barH) + Int(textH)
        let ciCtx = try ggMakeContext(W, H)
        ciCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ciCtx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let ciContext = CIContext(options: nil)
        guard let cg = ciContext.createCGImage(out, from: out.extent) else { throw EngineError.ioFailure(message: "Barcode render failed.") }
        // cg row0 top; draw stretched into top-origin bar area
        ggDrawImageTop(ciCtx, cg, x: CGFloat(quiet), yTop: 0, w: CGFloat(Int(ceil(out.extent.width)) * modPx), h: barH, canvasH: CGFloat(H))
        if includeText {
            let font = ggFont(size: CGFloat(modPx * 4), bold: false)
            let bl = CGFloat(H) - barH - CGFloat(modPx * 4) + CGFloat(modPx)
            ggDrawLine(ciCtx, valueRaw, font: font, color: CGColor(red: 0, green: 0, blue: 0, alpha: 1), x: CGFloat(W) / 2, baselineY: bl, align: "center")
        }
        guard let img = ciCtx.makeImage() else { throw EngineError.ioFailure(message: "Barcode render failed.") }
        return (img, valueRaw, bcid)
    case "ean13":
        let digits = String(ggDigitsOnly(valueRaw).prefix(12))
        guard digits.count == 12 else { throw ggInvalid(slug, "EAN-13 needs 12 digits before the check digit.") }
        let full = digits + (try ggEAN13CheckDigit(digits))
        let runs = modulesToRuns(ggEAN13Modules(full))
        return (try ggRenderRuns(runs, displayText: full, slug: slug, scale: scale, heightOpt: heightOpt, includeText: includeText, quietModules: 11), full, bcid)
    case "ean8":
        let digits = String(ggDigitsOnly(valueRaw).prefix(7))
        guard digits.count == 7 else { throw ggInvalid(slug, "EAN-8 needs 7 digits before the check digit.") }
        let full = digits + ggEAN8CheckDigit(digits)
        let runs = modulesToRuns(ggEAN8Modules(full))
        return (try ggRenderRuns(runs, displayText: full, slug: slug, scale: scale, heightOpt: heightOpt, includeText: includeText, quietModules: 7), full, bcid)
    case "upca":
        let digits = String(ggDigitsOnly(valueRaw).prefix(11))
        guard digits.count == 11 else { throw ggInvalid(slug, "UPC-A needs 11 digits before the check digit.") }
        let full = digits + (try ggUPCACheckDigit(digits))
        let runs = modulesToRuns(ggUPCAModules(full))
        return (try ggRenderRuns(runs, displayText: full, slug: slug, scale: scale, heightOpt: heightOpt, includeText: includeText, quietModules: 9), full, bcid)
    case "code39":
        guard !valueRaw.isEmpty else { throw ggInvalid(slug, "Enter the barcode value.") }
        do {
            let runs = try ggCode39Runs(valueRaw)
            return (try ggRenderRuns(runs, displayText: valueRaw.uppercased(), slug: slug, scale: scale, heightOpt: heightOpt, includeText: includeText, quietModules: 10), valueRaw, bcid)
        } catch let e as EngineError {
            throw EngineError.invalidInput(slug: slug, message: e.errorDescription ?? "Invalid Code 39 value.")
        }
    case "itf14":
        let digits = ggDigitsOnly(valueRaw)
        let full: String
        if digits.count == 13 { full = digits + ggITF14CheckDigit(digits) }
        else if digits.count == 14 { full = digits }
        else { throw ggInvalid(slug, "ITF-14 needs 13 digits (check digit is computed) or 14 digits.") }
        let runs = ggITF14Runs(full)
        return (try ggRenderRuns(runs, displayText: full, slug: slug, scale: scale, heightOpt: heightOpt, includeText: includeText, quietModules: 10), full, bcid)
    default:
        throw EngineError.unsupported(slug: slug, reason: "Symbology \"\(bcid)\" is not supported natively (Code128, EAN-13, EAN-8, UPC-A, Code39 and ITF-14 are).")
    }
}

struct GGBarcodeEngine: ToolEngine {
    let slug: String
    let defaultSymbology: String
    let defaultValue: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        var value = ggStr(o, "value", defaultValue)
        if let t = input.text, !t.trimmingCharacters(in: .whitespaces).isEmpty { value = t.trimmingCharacters(in: .whitespaces) }
        var bcid = ggStr(o, "symbology", "")
        if bcid.isEmpty { bcid = ggStr(o, "format", defaultSymbology) }
        // Web barcode-generator.ts: ean13/upca/ean8 truncations happen inside helpers; our renderer does the same.
        let scale = ggNum(o, "scale", 3, 1, 20)
        let heightOpt = ggNum(o, "height", 12, 5, 100)
        let includeText = ggBool(o, "includeText", true)
        let (img, finalValue, finalBCID) = try ggBarcodeImage(slug: slug, valueRaw: value, symbologyRaw: bcid, scale: scale, heightOpt: heightOpt, includeText: includeText)
        return try ggImageOutput(slug: slug, image: img, name: "\(finalBCID)-\(finalValue).png", text: finalValue, metadata: ["symbology": .string(finalBCID), "value": .string(finalValue)])
    }
}
