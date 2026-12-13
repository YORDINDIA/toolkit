import Foundation
import ImageIO
import CoreGraphics
import CoreText

// MARK: - Formats

public enum GCImageFormat: String, Sendable {
    case png, jpeg, webp, avif, gif, bmp, ico

    public var ext: String { self == .jpeg ? "jpg" : rawValue }
    public var mime: String {
        switch self {
        case .png: return "image/png"
        case .jpeg: return "image/jpeg"
        case .webp: return "image/webp"
        case .avif: return "image/avif"
        case .gif: return "image/gif"
        case .bmp: return "image/bmp"
        case .ico: return "image/x-icon"
        }
    }
    public var uti: String {
        switch self {
        case .png: return "public.png"
        case .jpeg: return "public.jpeg"
        case .webp: return "org.webmproject.webp"
        case .avif: return "public.avif"
        case .gif: return "com.compuserve.gif"
        case .bmp: return "com.microsoft.bmp"
        case .ico: return "com.microsoft.ico"
        }
    }
    public static func fromUTI(_ uti: String?) -> GCImageFormat? {
        switch uti {
        case "public.png": return .png
        case "public.jpeg": return .jpeg
        case "org.webmproject.webp": return .webp
        case "public.avif": return .avif
        case "com.compuserve.gif": return .gif
        case "com.microsoft.bmp": return .bmp
        case "com.microsoft.ico": return .ico
        default: return nil
        }
    }
    public static func parse(_ raw: String, fallback: GCImageFormat) -> GCImageFormat {
        let s = raw.lowercased().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "image/", with: "")
        let norm = s == "jpg" ? "jpeg" : s
        return GCImageFormat(rawValue: norm) ?? fallback
    }
}

public let GCImageMaxPixels = 40_000_000

func gcInvalid(_ slug: String, _ message: String) -> EngineError { .invalidInput(slug: slug, message: message) }
func gcTooLarge(_ slug: String, _ message: String) -> EngineError { .tooLarge(slug: slug, message: message) }
func gcUnsupported(_ slug: String, _ reason: String) -> EngineError { .unsupported(slug: slug, reason: reason) }

func gcCheckCancelled(_ progress: ProgressSink) throws {
    if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
}

// MARK: - Options

func gcHas(_ input: ToolInput, _ key: String) -> Bool { input.options.values[key] != nil }

func gcOptDouble(_ input: ToolInput, _ key: String, _ fallback: Double) -> Double {
    guard gcHas(input, key) else { return fallback }
    return input.options.double(key, default: fallback)
}

/// Catalog ranges send quality as 1...100, web code as 0...1. Normalize both.
func gcQuality(_ input: ToolInput, _ fallback: Double = 0.85) -> Double {
    guard gcHas(input, "quality") else { return fallback }
    var q = input.options.double("quality", default: fallback)
    if q > 1 { q /= 100 }
    return min(1, max(0.01, q))
}

func gcOptString(_ input: ToolInput, _ key: String, _ fallback: String = "") -> String {
    gcHas(input, key) ? input.options.string(key, default: fallback) : fallback
}

func gcFormatOpt(_ input: ToolInput, _ fallback: GCImageFormat) -> GCImageFormat {
    for key in ["format", "to", "outputFormat", "exportFormat"] {
        if gcHas(input, key) {
            return GCImageFormat.parse(input.options.string(key), fallback: fallback)
        }
    }
    return fallback
}

// MARK: - Color

public struct GCImageRGB: Sendable { public var r: UInt8; public var g: UInt8; public var b: UInt8
    public init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }
    public var cgColor: CGColor { CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    public var hex: String { String(format: "#%02x%02x%02x", r, g, b) }
}

func gcParseColor(_ raw: String, fallback: GCImageRGB = GCImageRGB(r: 255, g: 255, b: 255)) -> GCImageRGB {
    var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    let names: [String: GCImageRGB] = [
        "black": .init(r: 0, g: 0, b: 0), "white": .init(r: 255, g: 255, b: 255),
        "red": .init(r: 255, g: 0, b: 0), "green": .init(r: 0, g: 128, b: 0),
        "blue": .init(r: 0, g: 0, b: 255), "yellow": .init(r: 255, g: 255, b: 0),
        "cyan": .init(r: 0, g: 255, b: 255), "magenta": .init(r: 255, g: 0, b: 255),
        "gray": .init(r: 128, g: 128, b: 128), "grey": .init(r: 128, g: 128, b: 128),
        "orange": .init(r: 255, g: 165, b: 0), "purple": .init(r: 128, g: 0, b: 128),
        "transparent": .init(r: 0, g: 0, b: 0),
    ]
    if let n = names[s] { return n }
    if s.hasPrefix("rgba(") || s.hasPrefix("rgb(") {
        let nums = s.components(separatedBy: CharacterSet(charactersIn: "(), ")).filter { !$0.isEmpty }
        if nums.count >= 3, let r = Double(nums[0]), let g = Double(nums[1]), let b = Double(nums[2]) {
            return GCImageRGB(r: UInt8(min(255, max(0, r))), g: UInt8(min(255, max(0, g))), b: UInt8(min(255, max(0, b))))
        }
    }
    s = s.hasPrefix("#") ? String(s.dropFirst()) : s
    if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
    if s.count == 8 { s = String(s.prefix(6)) }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return fallback }
    return GCImageRGB(r: UInt8((v >> 16) & 0xff), g: UInt8((v >> 8) & 0xff), b: UInt8(v & 0xff))
}

func gcColorOpt(_ input: ToolInput, _ key: String, _ fallback: String) -> GCImageRGB {
    gcParseColor(gcOptString(input, key, fallback), fallback: gcParseColor(fallback))
}

func gcRGBToHSL(_ c: GCImageRGB) -> (h: Double, s: Double, l: Double) {
    let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
    let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2
    if mx == mn { return (0, 0, l * 100) }
    let d = mx - mn
    let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
    var h: Double
    if mx == r { h = ((g - b) / d + (g < b ? 6 : 0)) * 60 }
    else if mx == g { h = ((b - r) / d + 2) * 60 }
    else { h = ((r - g) / d + 4) * 60 }
    return (h, s * 100, l * 100)
}

// MARK: - Naming

func gcBaseName(_ name: String) -> String {
    var base = (name as NSString).lastPathComponent
    if let dot = base.lastIndex(of: "."), dot != base.startIndex { base = String(base[..<dot]) }
    let cleaned = String(base.map { ch -> Character in
        if ch.isLetter || ch.isNumber || ch == "." || ch == "-" || ch == "_" || ch == " " || ch == "(" || ch == ")" { return ch }
        return "_"
    }).trimmingCharacters(in: .whitespaces)
    let cut = cleaned.count > 120 ? String(cleaned.prefix(120)) : cleaned
    return cut.isEmpty ? "image" : cut
}

func gcSafeFileName(_ name: String) -> String {
    let last = (name as NSString).lastPathComponent
    let cleaned = String(last.map { ch -> Character in
        if ch.isLetter || ch.isNumber || ch == "." || ch == "-" || ch == "_" || ch == " " || ch == "(" || ch == ")" { return ch }
        return "_"
    })
    let cut = cleaned.count > 180 ? String(cleaned.prefix(180)) : cleaned
    return cut.isEmpty ? "file" : cut
}

func gcDedupNames(_ names: [String]) -> [String] {
    var used = Set<String>(); var out: [String] = []
    for raw in names {
        var name = gcSafeFileName(raw)
        var n = used.count
        while used.contains(name) {
            n += 1
            if let dot = name.lastIndex(of: "."), dot != name.startIndex {
                name = "\(name[..<dot])-\(n)\(name[dot...])"
            } else { name = "\(name)-\(n)" }
        }
        used.insert(name); out.append(name)
    }
    return out
}

func gcSimplifyRatio(_ w: Int, _ h: Int) -> String {
    func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
    let g = gcd(max(1, w), max(1, h))
    let d = g == 0 ? 1 : g
    return "\(max(1, w) / d):\(max(1, h) / d)"
}

func gcClampInt(_ v: Double, _ lo: Int, _ hi: Int) -> Int {
    if !v.isFinite { return lo }
    return min(hi, max(lo, Int(v.rounded())))
}

// MARK: - File requirements

func gcRequireFiles(_ input: ToolInput, slug: String, min: Int = 1, max: Int = Int.max) throws -> [NamedBytes] {
    let files = input.files.filter { !$0.data.isEmpty }
    if files.count < min {
        throw gcInvalid(slug, "Add at least \(min) image\(min == 1 ? "" : "s") to run this tool.")
    }
    if files.count > max {
        throw gcInvalid(slug, "This tool accepts at most \(max) files. You supplied \(files.count).")
    }
    return files
}

// MARK: - Decode

public struct GCImageDecoded {
    public let image: CGImage
    public let rawWidth: Int
    public let rawHeight: Int
    public let orientation: Int
    public let properties: [String: Any]
    public let format: GCImageFormat?
    public let name: String
    public let data: Data

    public var width: Int { image.width }
    public var height: Int { image.height }
}

func gcCheckPixelCap(_ w: Int, _ h: Int, slug: String, name: String) throws {
    if w <= 0 || h <= 0 { throw gcInvalid(slug, "\"\(name)\" has zero dimensions.") }
    if w > GCImageMaxPixels || h > GCImageMaxPixels / max(1, w) {
        throw gcTooLarge(slug, "\"\(name)\" is too large (\(w)×\(h)). Resize it below 40 megapixels first.")
    }
}

func gcDecodeData(_ data: Data, slug: String, name: String, applyOrientation: Bool = true) throws -> GCImageDecoded {
    guard !data.isEmpty, let src = CGImageSourceCreateWithData(data as CFData, nil) else {
        throw gcInvalid(slug, "Cannot decode \"\(name)\". The file is corrupt or its format is unsupported.")
    }
    guard CGImageSourceGetCount(src) > 0 else {
        throw gcInvalid(slug, "Cannot decode \"\(name)\". The file is corrupt or its format is unsupported.")
    }
    let format = GCImageFormat.fromUTI(CGImageSourceGetType(src) as String?)
    let props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]) ?? [:]
    let pw = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
    let ph = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
    try gcCheckPixelCap(pw, ph, slug: slug, name: name)
    guard let raw = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        throw gcInvalid(slug, "Cannot decode \"\(name)\". The file is corrupt or its format is unsupported.")
    }
    let orientation = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
    var image = raw
    if applyOrientation && orientation > 1 && orientation <= 8 {
        image = try gcApplyOrientation(raw, orientation: orientation, slug: slug)
    }
    return GCImageDecoded(image: image, rawWidth: pw, rawHeight: ph, orientation: orientation,
                          properties: props, format: format, name: name, data: data)
}

func gcDecode(_ file: NamedBytes, slug: String, applyOrientation: Bool = true) throws -> GCImageDecoded {
    try gcDecodeData(file.data, slug: slug, name: file.name.isEmpty ? "image" : file.name, applyOrientation: applyOrientation)
}

func gcDecodeAllFrames(_ file: NamedBytes, slug: String) throws -> [GCImageDecoded] {
    guard let src = CGImageSourceCreateWithData(file.data as CFData, nil) else {
        throw gcInvalid(slug, "Cannot decode \"\(file.name)\". The file is corrupt or its format is unsupported.")
    }
    let count = CGImageSourceGetCount(src)
    guard count > 0 else { throw gcInvalid(slug, "Cannot decode \"\(file.name)\". No frames found.") }
    var out: [GCImageDecoded] = []
    for i in 0..<count {
        let props = (CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [String: Any]) ?? [:]
        let pw = (props[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        let ph = (props[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        try gcCheckPixelCap(pw, ph, slug: slug, name: file.name)
        guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else {
            throw gcInvalid(slug, "Cannot decode frame \(i + 1) of \"\(file.name)\".")
        }
        out.append(GCImageDecoded(image: img, rawWidth: pw, rawHeight: ph,
                                   orientation: (props[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1,
                                   properties: props, format: .gif, name: file.name, data: file.data))
    }
    return out
}

// MARK: - Pixel buffers (premultipliedLast RGBA, top row first)

func gcMakeContext(width: Int, height: Int) -> CGContext? {
    guard width > 0, height > 0 else { return nil }
    let cs = CGColorSpaceCreateDeviceRGB()
    return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                     bytesPerRow: width * 4, space: cs,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}

func gcPixels(of image: CGImage, slug: String) throws -> (w: Int, h: Int, bytes: [UInt8]) {
    let w = image.width, h = image.height
    guard w > 0, h > 0, let ctx = gcMakeContext(width: w, height: h) else {
        throw gcInvalid(slug, "Cannot read pixels from the decoded image.")
    }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let data = ctx.data else { throw gcInvalid(slug, "Cannot read pixels from the decoded image.") }
    let ptr = data.assumingMemoryBound(to: UInt8.self)
    let bytes = [UInt8](UnsafeBufferPointer(start: ptr, count: w * h * 4))
    return (w, h, bytes)
}

func gcImageFromPixels(w: Int, h: Int, bytes: [UInt8], slug: String) throws -> CGImage {
    guard bytes.count == w * h * 4, let ctx = gcMakeContext(width: w, height: h) else {
        throw gcInvalid(slug, "Cannot build an image from pixels.")
    }
    guard let dest = ctx.data else { throw gcInvalid(slug, "Cannot build an image from pixels.") }
    var copy = bytes
    copy.withUnsafeMutableBytes { raw in
        if let base = raw.baseAddress { memcpy(dest, base, w * h * 4) }
    }
    guard let img = ctx.makeImage() else { throw gcInvalid(slug, "Cannot build an image from pixels.") }
    return img
}

func gcDrawingContext(width: Int, height: Int, slug: String, background: GCImageRGB?) throws -> CGContext {
    guard let ctx = gcMakeContext(width: width, height: height) else {
        throw gcInvalid(slug, "Cannot create a \(width)×\(height) canvas.")
    }
    if let bg = background {
        ctx.setFillColor(bg.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    return ctx
}

func gcFinish(_ ctx: CGContext, slug: String) throws -> CGImage {
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Failed to render the output image.") }
    return img
}

func gcFlatten(_ image: CGImage, background: GCImageRGB, slug: String) throws -> CGImage {
    let ctx = try gcDrawingContext(width: image.width, height: image.height, slug: slug, background: background)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return try gcFinish(ctx, slug: slug)
}

/// EXIF orientation correction on a top-down RGBA buffer (mirrors the formulas
/// verified against the reference transpose used by browser decoders).
func gcApplyOrientation(_ image: CGImage, orientation: Int, slug: String) throws -> CGImage {
    if orientation <= 1 || orientation > 8 { return image }
    let (w, h, px) = try gcPixels(of: image, slug: slug)
    let swap = orientation >= 5
    let nw = swap ? h : w, nh = swap ? w : h
    var out = [UInt8](repeating: 0, count: nw * nh * 4)
    func src(_ x: Int, _ y: Int) -> Int { (y * w + x) * 4 }
    for dy in 0..<nh {
        for dx in 0..<nw {
            let sx: Int, sy: Int
            switch orientation {
            case 2: sx = w - 1 - dx; sy = dy
            case 3: sx = w - 1 - dx; sy = h - 1 - dy
            case 4: sx = dx; sy = h - 1 - dy
            case 5: sx = dy; sy = dx
            case 6: sx = dy; sy = h - 1 - dx
            case 7: sx = w - 1 - dy; sy = h - 1 - dx
            case 8: sx = w - 1 - dy; sy = dx
            default: sx = dx; sy = dy
            }
            let s = src(sx, sy), d = (dy * nw + dx) * 4
            out[d] = px[s]; out[d + 1] = px[s + 1]; out[d + 2] = px[s + 2]; out[d + 3] = px[s + 3]
        }
    }
    return try gcImageFromPixels(w: nw, h: nh, bytes: out, slug: slug)
}

// MARK: - Encode

func gcAssertEncodable(_ format: GCImageFormat, slug: String) throws {
    if format == .webp {
        throw gcUnsupported(slug, "WebP encoding is not available in ImageIO on this platform (codec). Choose PNG or JPEG.")
    }
    if format == .gif {
        throw gcUnsupported(slug, "GIF encoding is not available in ImageIO on this platform (codec). Choose PNG or JPEG.")
    }
}

/// Encodes an image. Returns bytes only when the magic bytes match `format`.
func gcEncode(_ image: CGImage, format: GCImageFormat, quality: Double = 1, background: GCImageRGB? = nil, slug: String) throws -> Data {
    try gcAssertEncodable(format, slug: slug)
    var source = image
    if format == .jpeg || format == .bmp {
        source = try gcFlatten(image, background: background ?? GCImageRGB(r: 255, g: 255, b: 255), slug: slug)
    }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, format.uti as CFString, 1, nil) else {
        throw gcUnsupported(slug, "\(format.rawValue.uppercased()) encoding is not supported on this platform (codec). Choose PNG or JPEG.")
    }
    var props: [CFString: Any] = [:]
    if quality < 0.999, format == .jpeg || format == .avif {
        props[kCGImageDestinationLossyCompressionQuality] = NSNumber(value: quality)
    }
    CGImageDestinationAddImage(dest, source, props as CFDictionary)
    guard CGImageDestinationFinalize(dest), data.length > 0 else {
        throw EngineError.ioFailure(message: "Failed to encode \(format.rawValue.uppercased()) data.")
    }
    let bytes = Data(data)
    guard gcMagicMatches(bytes, format: format) else {
        throw EngineError.ioFailure(message: "Encoder produced bytes that do not match the requested \(format.rawValue.uppercased()) format.")
    }
    return bytes
}

func gcMagicMatches(_ data: Data, format: GCImageFormat) -> Bool {
    let b = [UInt8](data.prefix(16))
    switch format {
    case .png: return b.count >= 8 && b[0] == 137 && b[1] == 80 && b[2] == 78 && b[3] == 71 && b[4] == 13 && b[5] == 10 && b[6] == 26 && b[7] == 10
    case .jpeg: return b.count >= 2 && b[0] == 0xff && b[1] == 0xd8
    case .bmp: return b.count >= 2 && b[0] == 0x42 && b[1] == 0x4d
    case .gif: return b.count >= 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38
    case .avif:
        guard b.count >= 12 else { return false }
        let box = String(bytes: b[4..<8], encoding: .ascii) ?? ""
        let brand = String(bytes: b[8..<12], encoding: .ascii) ?? ""
        return box == "ftyp" && ["avif", "avis", "mif1", "msf1"].contains(brand)
    case .webp: return b.count >= 12 && String(bytes: b[0..<4], encoding: .ascii) == "RIFF" && String(bytes: b[8..<12], encoding: .ascii) == "WEBP"
    case .ico: return b.count >= 4 && b[0] == 0 && b[1] == 0 && b[2] == 1 && b[3] == 0
    }
}

func gcNamedFile(_ name: String, data: Data, format: GCImageFormat) -> NamedBytes {
    NamedBytes(name: name, data: data, typeIdentifier: format.uti)
}

func gcImageOutput(data: Data, format: GCImageFormat, name: String, width: Int, height: Int, notice: String? = nil, metadata: [String: MetadataValue] = [:]) -> ToolOutput {
    ToolOutput(preview: PreviewPayload(kind: .image, data: data, mime: format.mime, width: width, height: height, caption: name),
               files: [gcNamedFile(name, data: data, format: format)],
               metadata: metadata, notice: notice)
}

// MARK: - Geometry primitives

func gcResize(_ image: CGImage, targetW: Int, targetH: Int, mode: String, background: GCImageRGB, slug: String) throws -> CGImage {
    let ctx = try gcDrawingContext(width: targetW, height: targetH, slug: slug, background: background)
    ctx.interpolationQuality = .high
    let sw = CGFloat(image.width), sh = CGFloat(image.height)
    let rect: CGRect
    switch mode {
    case "stretch":
        rect = CGRect(x: 0, y: 0, width: targetW, height: targetH)
    case "contain", "fit":
        let s = min(CGFloat(targetW) / sw, CGFloat(targetH) / sh)
        let dw = sw * s, dh = sh * s
        rect = CGRect(x: (CGFloat(targetW) - dw) / 2, y: (CGFloat(targetH) - dh) / 2, width: dw, height: dh)
    default: // cover
        let s = max(CGFloat(targetW) / sw, CGFloat(targetH) / sh)
        let dw = sw * s, dh = sh * s
        rect = CGRect(x: (CGFloat(targetW) - dw) / 2, y: (CGFloat(targetH) - dh) / 2, width: dw, height: dh)
    }
    ctx.draw(image, in: rect)
    return try gcFinish(ctx, slug: slug)
}

func gcCropPixels(image: CGImage, x: Int, y: Int, w: Int, h: Int, slug: String) throws -> CGImage {
    let (sw, sh, px) = try gcPixels(of: image, slug: slug)
    let cx = min(max(0, x), sw - 1), cy = min(max(0, y), sh - 1)
    let cw = max(1, min(w, sw - cx)), ch = max(1, min(h, sh - cy))
    var out = [UInt8](repeating: 0, count: cw * ch * 4)
    for row in 0..<ch {
        let s = ((cy + row) * sw + cx) * 4
        out.replaceSubrange(row * cw * 4..<(row + 1) * cw * 4, with: px[s..<(s + cw * 4)])
    }
    return try gcImageFromPixels(w: cw, h: ch, bytes: out, slug: slug)
}

func gcTransform(_ image: CGImage, degrees: Double, flipH: Bool, flipV: Bool, background: GCImageRGB, slug: String) throws -> CGImage {
    let deg = ((degrees.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
    let rad = deg * Double.pi / 180
    let cos = abs(cos(rad)), sin = abs(sin(rad))
    let ow = max(1, Int(ceil(Double(image.width) * cos + Double(image.height) * sin - 0.0001)))
    let oh = max(1, Int(ceil(Double(image.width) * sin + Double(image.height) * cos - 0.0001)))
    let ctx = try gcDrawingContext(width: ow, height: oh, slug: slug, background: background)
    ctx.interpolationQuality = .high
    ctx.translateBy(x: CGFloat(ow) / 2, y: CGFloat(oh) / 2)
    // Canvas rotate() is clockwise on screen; CGContext rotate is counter-clockwise.
    ctx.rotate(by: CGFloat(-rad))
    ctx.scaleBy(x: flipH ? -1 : 1, y: flipV ? -1 : 1)
    let w = CGFloat(image.width), h = CGFloat(image.height)
    ctx.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    return try gcFinish(ctx, slug: slug)
}

func gcRoundedRectPath(_ ctx: CGContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat) {
    let rad = min(r, w / 2, h / 2)
    ctx.move(to: CGPoint(x: x + rad, y: y))
    ctx.addLine(to: CGPoint(x: x + w - rad, y: y))
    ctx.addQuadCurve(to: CGPoint(x: x + w, y: y + rad), control: CGPoint(x: x + w, y: y))
    ctx.addLine(to: CGPoint(x: x + w, y: y + h - rad))
    ctx.addQuadCurve(to: CGPoint(x: x + w, y: y + h), control: CGPoint(x: x + w, y: y + h - rad))
    ctx.addLine(to: CGPoint(x: x + rad, y: y + h))
    ctx.addQuadCurve(to: CGPoint(x: x, y: y + h), control: CGPoint(x: x, y: y + h - rad))
    ctx.addLine(to: CGPoint(x: x, y: y + rad))
    ctx.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x, y: y + rad))
    ctx.closePath()
}

// MARK: - Text drawing (CoreText, flipped-space helper)

/// Draws one line of text. `topY` is measured from the top of the bitmap.
func gcDrawTextLine(_ ctx: CGContext, text: String, x: CGFloat, topY: CGFloat, canvasH: CGFloat, fontSize: CGFloat, color: GCImageRGB, alpha: Double = 1) {
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
    var attrs: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: color.cgColor,
    ]
    if alpha < 1 {
        let c = CGColor(red: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255, alpha: CGFloat(alpha))
        attrs[kCTForegroundColorAttributeName] = c
    }
    let attr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attr)
    ctx.saveGState()
    ctx.translateBy(x: 0, y: canvasH)
    ctx.scaleBy(x: 1, y: -1)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

// MARK: - ZIP (stored, no compression)

func gcCRC32(_ data: Data) -> UInt32 {
    var table = [UInt32](repeating: 0, count: 256)
    for i in 0..<256 {
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1 }
        table[i] = c
    }
    var crc: UInt32 = 0xffffffff
    for b in data { crc = table[Int((crc ^ UInt32(b)) & 0xff)] ^ (crc >> 8) }
    return crc ^ 0xffffffff
}

func gcAppendLE16(_ data: inout Data, _ v: UInt16) {
    data.append(UInt8(v & 0xff)); data.append(UInt8((v >> 8) & 0xff))
}
func gcAppendLE32(_ data: inout Data, _ v: UInt32) {
    for i in 0..<4 { data.append(UInt8((v >> UInt32(i * 8)) & 0xff)) }
}

/// Stored ZIP archive. Member names are sanitized and de-duplicated (web parity).
func gcBuildZip(_ files: [(name: String, data: Data)], slug: String) throws -> Data {
    guard !files.isEmpty else { throw gcInvalid(slug, "There are no files to package into a ZIP.") }
    let names = gcDedupNames(files.map { $0.name })
    var out = Data()
    struct Central { var name: [UInt8]; var crc: UInt32; var size: UInt32; var offset: UInt32 }
    var centrals: [Central] = []
    for (index, file) in files.enumerated() {
        let nameBytes = [UInt8](names[index].utf8)
        let crc = gcCRC32(file.data)
        let offset = UInt32(out.count)
        gcAppendLE32(&out, 0x04034b50)
        gcAppendLE16(&out, 20)      // version needed
        gcAppendLE16(&out, 0x0800)  // UTF-8 name flag
        gcAppendLE16(&out, 0)       // stored
        gcAppendLE16(&out, 0)       // time
        gcAppendLE16(&out, 0x21)    // date 1980-01-01
        gcAppendLE32(&out, crc)
        gcAppendLE32(&out, UInt32(file.data.count))
        gcAppendLE32(&out, UInt32(file.data.count))
        gcAppendLE16(&out, UInt16(nameBytes.count))
        gcAppendLE16(&out, 0)
        out.append(contentsOf: nameBytes)
        out.append(file.data)
        centrals.append(Central(name: nameBytes, crc: crc, size: UInt32(file.data.count), offset: offset))
    }
    let centralStart = UInt32(out.count)
    for c in centrals {
        gcAppendLE32(&out, 0x02014b50)
        gcAppendLE16(&out, 20)
        gcAppendLE16(&out, 20)
        gcAppendLE16(&out, 0x0800)
        gcAppendLE16(&out, 0)
        gcAppendLE16(&out, 0)
        gcAppendLE16(&out, 0x21)
        gcAppendLE32(&out, c.crc)
        gcAppendLE32(&out, c.size)
        gcAppendLE32(&out, c.size)
        gcAppendLE16(&out, UInt16(c.name.count))
        gcAppendLE16(&out, 0); gcAppendLE16(&out, 0); gcAppendLE16(&out, 0); gcAppendLE16(&out, 0)
        gcAppendLE32(&out, 0)
        gcAppendLE32(&out, c.offset)
        out.append(contentsOf: c.name)
    }
    let centralSize = UInt32(out.count) - centralStart
    gcAppendLE32(&out, 0x06054b50)
    gcAppendLE16(&out, 0); gcAppendLE16(&out, 0)
    gcAppendLE16(&out, UInt16(centrals.count)); gcAppendLE16(&out, UInt16(centrals.count))
    gcAppendLE32(&out, centralSize)
    gcAppendLE32(&out, centralStart)
    gcAppendLE16(&out, 0)
    return out
}

