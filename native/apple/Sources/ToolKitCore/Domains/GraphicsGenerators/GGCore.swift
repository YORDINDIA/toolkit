import Foundation
import CoreGraphics
import CoreImage
import CoreText
import ImageIO
import UniformTypeIdentifiers

// MARK: - Option helpers (web num/str/parseNumber semantics)

struct GGRGB: Equatable { var r: Double; var g: Double; var b: Double } // 0-255

func ggClamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }
func ggRoundHalfUp(_ v: Double) -> Double { (v + 1e-9).rounded(.toNearestOrAwayFromZero) }

func ggNum(_ o: OptionBag, _ key: String, _ fallback: Double, _ lo: Double = -1e6, _ hi: Double = 1e6) -> Double {
    guard let v = o.values[key]?.doubleValue, v.isFinite else { return fallback }
    return min(hi, max(lo, v))
}
func ggNumOpt(_ o: OptionBag, _ key: String) -> Double? {
    guard let v = o.values[key]?.doubleValue, v.isFinite else { return nil }
    return v
}
func ggStr(_ o: OptionBag, _ key: String, _ fallback: String = "") -> String {
    guard let v = o.values[key] else { return fallback }
    switch v {
    case .string(let s): return s
    case .number(let n): return ggJSNum(n)
    case .bool(let b): return b ? "true" : "false"
    case .list(let items): return items.first ?? fallback
    }
}
func ggBool(_ o: OptionBag, _ key: String, _ fallback: Bool = false) -> Bool {
    guard let v = o.values[key] else { return fallback }
    return v.boolValue ?? fallback
}
func ggHas(_ o: OptionBag, _ key: String) -> Bool { o.values[key] != nil }

/// JS Number->String for typical option magnitudes.
func ggJSNum(_ v: Double) -> String {
    if v == 0 { return "0" }
    if v.truncatingRemainder(dividingBy: 1) == 0 && abs(v) < 9e15 { return String(Int64(v)) }
    var s = String(format: "%.10f", v)
    while s.contains(".") && s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    if s == "-0" { return "0" }
    return s
}
func ggFixed(_ v: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", v) }
func ggIntStr(_ v: Double) -> String { ggJSNum(ggRoundHalfUp(v) == v.rounded(.down) && v >= 0 ? v : v) }
func ggNumStr(_ v: Double) -> String { ggJSNum(v) }

func ggColorsList(_ o: OptionBag, _ key: String, fallback: [String]) -> [String] {
    if let v = o.values[key] {
        switch v {
        case .list(let items):
            let r = items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !r.isEmpty { return r }
        case .string(let s):
            let r = s.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !r.isEmpty { return r }
        default: break
        }
    }
    return fallback
}

// MARK: - Color (port of images/helpers/color.ts + design/helpers/color.ts)

func ggHexToRGB(_ hex: String) -> GGRGB? {
    var raw = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^#", with: "", options: .regularExpression)
    if raw.count == 3 { raw = raw.map { "\( $0)\($0)" }.joined() }
    if raw.count == 8 { raw = String(raw.prefix(6)) }
    guard raw.count == 6, Int(raw, radix: 16) != nil else { return nil }
    let n = Int(raw, radix: 16)!
    return GGRGB(r: Double((n >> 16) & 255), g: Double((n >> 8) & 255), b: Double(n & 255))
}
func ggRGBHex(_ c: GGRGB) -> String {
    func p(_ v: Double) -> String { let s = String(Int(ggClamp(ggRoundHalfUp(v), 0, 255)), radix: 16); return s.count == 1 ? "0" + s : s }
    return "#\(p(c.r))\(p(c.g))\(p(c.b))"
}
func ggParseColor(_ input: String, fallback: String = "#000000") -> GGRGB {
    let text = input.trimmingCharacters(in: .whitespaces)
    if let h = ggHexToRGB(text) { return h }
    // rgb()/rgba()
    if let m = ggRegex(#"^rgba?\(\s*([\d.]+)\s*[, ]\s*([\d.]+)\s*[, ]\s*([\d.]+)"#, text, caseInsensitive: true) {
        return GGRGB(r: ggClamp(Double(m[1]) ?? 0, 0, 255), g: ggClamp(Double(m[2]) ?? 0, 0, 255), b: ggClamp(Double(m[3]) ?? 0, 0, 255))
    }
    if let m = ggRegex(#"^hsla?\(\s*([\d.]+)\s*[, ]\s*([\d.]+)%?\s*[, ]\s*([\d.]+)%?"#, text, caseInsensitive: true) {
        return ggHSLToRGB(h: Double(m[1]) ?? 0, s: Double(m[2]) ?? 0, l: Double(m[3]) ?? 0)
    }
    let names: [String: String] = ["black": "#000000", "white": "#ffffff", "red": "#ff0000", "green": "#008000", "blue": "#0000ff", "yellow": "#ffff00", "cyan": "#00ffff", "magenta": "#ff00ff", "gray": "#808080", "grey": "#808080", "orange": "#ffa500", "purple": "#800080", "transparent": "#000000"]
    if let named = names[text.lowercased()], let h = ggHexToRGB(named) { return h }
    return ggHexToRGB(fallback) ?? GGRGB(r: 0, g: 0, b: 0)
}
func ggRegex(_ pattern: String, _ s: String, caseInsensitive: Bool = false) -> [String]? {
    let opts: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
    guard let re = try? NSRegularExpression(pattern: pattern, options: opts) else { return nil }
    let ns = s as NSString
    guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
    return (1..<m.numberOfRanges).map { idx in
        let r = m.range(at: idx)
        return r.location == NSNotFound ? "" : ns.substring(with: r)
    }
}
struct GGHSL { var h: Double; var s: Double; var l: Double } // degrees, percent
func ggRGBToHSL(_ c: GGRGB) -> GGHSL {
    let rn = c.r / 255, gn = c.g / 255, bn = c.b / 255
    let maxv = max(rn, gn, bn), minv = min(rn, gn, bn)
    let l = (maxv + minv) / 2
    var h = 0.0, s = 0.0
    let d = maxv - minv
    if d != 0 {
        s = l > 0.5 ? d / (2 - maxv - minv) : d / (maxv + minv)
        if maxv == rn { h = ((gn - bn) / d + (gn < bn ? 6 : 0)) * 60 }
        else if maxv == gn { h = ((bn - rn) / d + 2) * 60 }
        else { h = ((rn - gn) / d + 4) * 60 }
    }
    return GGHSL(h: ggRoundHalfUp(h * 100) / 100, s: s * 100, l: l * 100)
}
func ggHSLToRGB(h: Double, s: Double, l: Double) -> GGRGB {
    let hn = ((h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)) / 360
    let sn = ggClamp(s / 100, 0, 1), ln = ggClamp(l / 100, 0, 1)
    if sn == 0 { let v = ggRoundHalfUp(ln * 255); return GGRGB(r: v, g: v, b: v) }
    let q = ln < 0.5 ? ln * (1 + sn) : ln + sn - ln * sn
    let p = 2 * ln - q
    func hue(_ t0: Double) -> Double {
        var t = t0
        if t < 0 { t += 1 }; if t > 1 { t -= 1 }
        if t < 1.0 / 6 { return p + (q - p) * 6 * t }
        if t < 1.0 / 2 { return q }
        if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
        return p
    }
    return GGRGB(r: ggRoundHalfUp(hue(hn + 1.0/3) * 255), g: ggRoundHalfUp(hue(hn) * 255), b: ggRoundHalfUp(hue(hn - 1.0/3) * 255))
}
func ggLuminance(_ c: GGRGB) -> Double {
    func lin(_ ch: Double) -> Double { let v = ch / 255; return v <= 0.04045 ? v / 12.92 : pow(v, 2.4) }
    // JS uses ((c+0.055)/1.055)**2.4 for c>0.04045 branch simplified in web? web: ((c+0.055)/1.055)**2.4 — replicate:
    func lin2(_ ch: Double) -> Double { let v = ch / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    _ = lin
    return 0.2126 * lin2(c.r) + 0.7152 * lin2(c.g) + 0.0722 * lin2(c.b)
}
func ggContrast(_ a: GGRGB, _ b: GGRGB) -> Double {
    let l1 = ggLuminance(a), l2 = ggLuminance(b)
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
}
func ggCGColor(_ c: GGRGB, alpha: Double = 1) -> CGColor {
    CGColor(red: CGFloat(c.r / 255), green: CGFloat(c.g / 255), blue: CGFloat(c.b / 255), alpha: CGFloat(ggClamp(alpha, 0, 1)))
}
func ggCGColorStr(_ s: String, alpha: Double? = nil) -> CGColor {
    // parse rgba alpha if present
    var a = alpha ?? 1
    if alpha == nil, let m = ggRegex(#"rgba?\([^)]*?/\s*([\d.]+)\)"#, s) { a = Double(m[0]) ?? 1 }
    if alpha == nil, let m = ggRegex(#"^rgba\(\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*,\s*([\d.]+)\s*\)"#, s, caseInsensitive: true) { a = Double(m[0]) ?? 1 }
    let c = ggParseColor(s, fallback: "#000000")
    return ggCGColor(c, alpha: a)
}

// OKLCH (design color.ts)
func ggSRGBToLinear(_ ch: Double) -> Double { let c = ch / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
func ggLinearToSRGB(_ ch: Double) -> Double { let c = ggClamp(ch, 0, 1); return 255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1.0 / 2.4) - 0.055) }
func ggRGBToOKLCH(_ rgb: GGRGB) -> (l: Double, c: Double, h: Double) {
    let r = ggSRGBToLinear(rgb.r), g = ggSRGBToLinear(rgb.g), b = ggSRGBToLinear(rgb.b)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s
    let a = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
    let bb = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
    let c = hypot(a, bb)
    var h = atan2(bb, a) * 180 / Double.pi
    if h < 0 { h += 360 }
    return (ggRoundHalfUp(L * 10000) / 100, ggRoundHalfUp(c * 10000) / 10000, ggRoundHalfUp(h * 100) / 100)
}
func ggOKLCHCss(_ o: (l: Double, c: Double, h: Double)) -> String {
    "oklch(\(ggFixed(o.l / 100, 3)) \(ggFixed(o.c, 4)) \(String(Int(ggRoundHalfUp(o.h))))deg)"
}

// Seeded LCG (web seeded(): state*16807 % 2147483647)
struct GGSeeded {
    var state: Int64
    init(_ seed: Double) {
        var s = Int64(abs(Int64(ggRoundHalfUp(seed)) )) % 2147483647
        if s == 0 { s = 1 }
        state = s
    }
    // web: Math.abs(Math.round(seed)||1) % 2147483647 ; if seed 0 ->1
    init(seedRaw: Double) {
        let r = Int64(ggRoundHalfUp(seedRaw))
        var s = abs(r == 0 ? 1 : r) % 2147483647
        if s == 0 { s = 1 }
        state = s
    }
    mutating func next() -> Double {
        state = (state * 16807) % 2147483647
        return Double(state - 1) / 2147483646.0
    }
}

// MARK: - Image IO

func ggDecodeImage(_ data: Data, slug: String) throws -> CGImage {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw EngineError.invalidInput(slug: slug, message: "Input is not a valid image.")
    }
    return img
}
func ggFirstFile(_ input: ToolInput, slug: String) throws -> NamedBytes {
    guard let f = input.files.first else {
        throw EngineError.invalidInput(slug: slug, message: "Upload an image file.")
    }
    return f
}
func ggMakeContext(_ w: Int, _ h: Int) throws -> CGContext {
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw EngineError.ioFailure(message: "Could not create an image context.")
    }
    ctx.interpolationQuality = .high
    return ctx
}
func ggEncode(_ image: CGImage, format: String, quality: Double = 0.95) throws -> Data {
    let uti: String
    switch format.lowercased() {
    case "png": uti = UTType.png.identifier
    case "jpeg", "jpg": uti = UTType.jpeg.identifier
    case "gif": uti = "com.compuserve.gif"
    case "bmp": uti = "com.microsoft.bmp"
    case "tiff": uti = UTType.tiff.identifier
    case "heic": uti = UTType.heic.identifier
    case "webp": throw EngineError.unsupported(slug: "", reason: "codec: WebP encoding is not available in ImageIO on this platform.")
    default: uti = UTType.png.identifier
    }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, uti as CFString, 1, nil) else {
        throw EngineError.ioFailure(message: "Could not encode image as \(format).")
    }
    var props: [CFString: Any] = [:]
    if uti == UTType.jpeg.identifier { props[kCGImageDestinationLossyCompressionQuality] = ggClamp(quality, 0.01, 1) }
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        throw EngineError.ioFailure(message: "Could not encode image as \(format).")
    }
    return Data(data)
}
func ggEncodePNG(_ image: CGImage) throws -> Data { try ggEncode(image, format: "png") }

// Top-origin rect -> CG bottom-origin rect for a canvas of height H
func ggRectBottom(_ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, _ H: CGFloat) -> CGRect {
    CGRect(x: x, y: H - yTop - h, width: w, height: h)
}
func ggFillTop(_ ctx: CGContext, _ color: CGColor, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) {
    ctx.setFillColor(color)
    ctx.fill(ggRectBottom(x, yTop, w, h, canvasH))
}
func ggDrawImageTop(_ ctx: CGContext, _ img: CGImage, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, canvasH: CGFloat) {
    ctx.draw(img, in: ggRectBottom(x, yTop, w, h, canvasH))
}
func ggRoundedPathTop(_ ctx: CGContext, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat, canvasH: CGFloat) {
    let rect = ggRectBottom(x, yTop, w, h, canvasH)
    let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    ctx.addPath(path)
}

// Pixel buffer access. Row 0 is the top row of the image.
func ggPixels(_ image: CGImage) throws -> (bytes: [UInt8], w: Int, h: Int) {
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    try bytes.withUnsafeMutableBytes { buf in
        guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw EngineError.ioFailure(message: "Could not read image pixels.")
        }
        // CGContext origin is bottom-left; drawing image then reading rows gives bottom row first in memory?
        // CGImageCreate from context data treats first row as top in Quartz 2D memory order used by CGContext.
        // We draw and then rely on byte order as stored (top row first for CGBitmapContext data from CGImage provider conventions).
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    // Un-premultiply approximately (alpha kept): for opaque images this is identity.
    return (bytes, w, h)
}
func ggImageFromPixels(_ bytes: [UInt8], w: Int, h: Int) throws -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
          let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
        throw EngineError.ioFailure(message: "Could not create image from pixels.")
    }
    return img
}
func ggApplyPixels(_ image: CGImage, _ transform: ([UInt8]) -> [UInt8]) throws -> CGImage {
    let (bytes, w, h) = try ggPixels(image)
    return try ggImageFromPixels(transform(bytes), w: w, h: h)
}

// MARK: - CoreText drawing (system fonts; Impact/Arial Black unavailable on iOS — gap noted in outputs)

func ggFont(size: CGFloat, bold: Bool = true, italic: Bool = false) -> CTFont {
    let name: String
    if bold && italic { name = "Helvetica-BoldOblique" }
    else if bold { name = "Helvetica-Bold" }
    else if italic { name = "Helvetica-Oblique" }
    else { name = "Helvetica" }
    return CTFontCreateWithName(name as CFString, size, nil)
}
func ggMeasure(_ text: String, font: CTFont) -> CGFloat {
    let attrs: [NSAttributedString.Key: Any] = [kCTFontAttributeName as NSAttributedString.Key: font]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    var adv: CGFloat = 0
    CTLineGetTypographicBounds(line, &adv, nil, nil)
    return adv
}
func ggWrapLines(_ text: String, font: CTFont, maxWidth: CGFloat) -> [String] {
    let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    guard !words.isEmpty else { return [] }
    var lines: [String] = []
    var current = words[0]
    for i in 1..<words.count {
        let cand = current + " " + words[i]
        if ggMeasure(cand, font: font) <= maxWidth { current = cand } else { lines.append(current); current = words[i] }
    }
    lines.append(current)
    return lines
}

/// Draw single line. baselineY is CG (bottom-origin) baseline. align center/left/right around x.
func ggDrawLine(_ ctx: CGContext, _ text: String, font: CTFont, color: CGColor, strokeColor: CGColor? = nil, strokeWidth: CGFloat = 0, x: CGFloat, baselineY: CGFloat, align: String = "center", alpha: CGFloat = 1) {
    var attrs: [NSAttributedString.Key: Any] = [
        kCTFontAttributeName as NSAttributedString.Key: font,
        kCTForegroundColorAttributeName as NSAttributedString.Key: color,
    ]
    if strokeWidth > 0, let sc = strokeColor {
        attrs[kCTStrokeWidthAttributeName as NSAttributedString.Key] = -strokeWidth
        attrs[kCTStrokeColorAttributeName as NSAttributedString.Key] = sc
    }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    var adv: CGFloat = 0
    CTLineGetTypographicBounds(line, &adv, nil, nil)
    var px = x
    if align == "center" { px = x - adv / 2 }
    else if align == "right" { px = x - adv }
    ctx.saveGState()
    ctx.setAlpha(CGFloat(ggClamp(Double(alpha), 0, 1)))
    ctx.textPosition = CGPoint(x: px, y: baselineY)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

/// Web-like text overlay (top/bottom/center/custom), uppercase unless disabled.
func ggDrawTextOverlay(_ ctx: CGContext, canvasW: CGFloat, canvasH: CGFloat, text: String,
                       position: String = "bottom", x: CGFloat? = nil, y: CGFloat? = nil,
                       fontSize: CGFloat, color: CGColor, strokeColor: CGColor? = nil, strokeWidth: CGFloat = 0,
                       bold: Bool = true, uppercase: Bool = true, align: String = "center",
                       background: CGColor? = nil, backgroundAlpha: Double = 0.75,
                       opacity: Double = 1, rotationDeg: Double = 0, padding: CGFloat? = nil) {
    let content = uppercase ? text.uppercased() : text
    let font = ggFont(size: fontSize, bold: bold)
    let maxWidth = max(20, canvasW * 0.9)
    let lines = ggWrapLines(content, font: font, maxWidth: maxWidth)
    let lineHeight = fontSize * 1.1
    let totalHeight = CGFloat(lines.count) * lineHeight
    let cx = x ?? canvasW / 2
    var topY: CGFloat
    switch position {
    case "top": topY = fontSize * 0.5
    case "center": topY = (canvasH - totalHeight) / 2
    case "custom": topY = y ?? (canvasH - totalHeight - fontSize * 0.5)
    default: topY = canvasH - totalHeight - fontSize * 0.5 // bottom
    }
    if position == "custom", let yy = y { topY = yy }
    let pad = padding ?? (fontSize * 0.3)
    ctx.saveGState()
    ctx.setAlpha(CGFloat(ggClamp(opacity, 0, 1)))
    if rotationDeg != 0 {
        let midYBottom = canvasH - (topY + totalHeight / 2)
        ctx.translateBy(x: cx, y: midYBottom)
        ctx.rotate(by: CGFloat(rotationDeg * Double.pi / 180))
        ctx.translateBy(x: -cx, y: -midYBottom)
    }
    if let bg = background {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(ggClamp(backgroundAlpha, 0, 1)) * CGFloat(ggClamp(opacity, 0, 1)))
        let bw = min(canvasW, maxWidth + pad * 2)
        var barX = cx - bw / 2
        if align == "left" { barX = cx - pad }
        if align == "right" { barX = cx - bw + pad }
        ggFillTop(ctx, bg, x: barX, yTop: topY - pad * 0.4, w: bw, h: totalHeight + pad * 0.8, canvasH: canvasH)
        ctx.restoreGState()
    }
    for (i, line) in lines.enumerated() {
        let lineTop = topY + CGFloat(i) * lineHeight
        // baseline from bottom: lineTop is distance from top; baseline sits ~fontSize below lineTop in top coords
        let baselineBottom = canvasH - lineTop - fontSize
        ggDrawLine(ctx, line, font: font, color: color, strokeColor: strokeColor, strokeWidth: strokeWidth,
                   x: cx, baselineY: baselineBottom, align: align, alpha: CGFloat(ggClamp(opacity, 0, 1)))
    }
    ctx.restoreGState()
}

func ggImageOutput(slug: String, image: CGImage, name: String, format: String = "png", quality: Double = 0.95, text: String? = nil, metadata: [String: MetadataValue] = [:], notice: String? = nil) throws -> ToolOutput {
    let data = try ggEncode(image, format: format, quality: quality)
    let mime = format == "jpeg" || format == "jpg" ? "image/jpeg" : format == "gif" ? "image/gif" : "image/png"
    let ext = format == "jpg" ? "jpg" : format
    var meta = metadata
    meta["width"] = .number(Double(image.width)); meta["height"] = .number(Double(image.height)); meta["bytes"] = .number(Double(data.count))
    return ToolOutput(text: text, preview: PreviewPayload(kind: .image, data: data, mime: mime, width: image.width, height: image.height, caption: "\(image.width)×\(image.height)"),
                      files: [NamedBytes(name: name, data: data, typeIdentifier: mime)], metadata: meta, notice: notice)
}
func ggTextOutput(_ text: String, metadata: [String: MetadataValue] = [:]) -> ToolOutput {
    ToolOutput(text: text, preview: PreviewPayload(kind: .code, text: text), metadata: metadata)
}
func ggInvalid(_ slug: String, _ msg: String) -> EngineError { .invalidInput(slug: slug, message: msg) }
