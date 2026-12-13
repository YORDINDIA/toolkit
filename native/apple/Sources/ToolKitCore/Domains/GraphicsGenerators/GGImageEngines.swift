import Foundation
import CoreGraphics
import CoreImage
import ImageIO

// MARK: - Text favicon (web helpers/ico.ts textIconCanvas + buildIco)

func ggTextIconImage(text: String, size: Int, o: OptionBag, slug: String) throws -> CGImage {
    let label = String(text.trimmingCharacters(in: .whitespaces).prefix(3))
    guard !label.isEmpty else { throw ggInvalid(slug, "Enter a letter, initials or emoji for the favicon.") }
    let s = max(16, min(1024, size))
    let ctx = try ggMakeContext(s, s)
    let bg = ggChromeColor(ggStr(o, "background", "#151922"))
    let radiusOpt = ggNum(o, "radius", 0.22, 0, 1)
    let radius = CGFloat(min(Double(s) / 2, max(0, radiusOpt * Double(s))))
    // web radius option is fraction via catalog (0.22) interestingly helpers use s*0.22 default then radius param in iconCanvas is px min(s/2, radius). favicon-generator passes radius number 0.22 directly -> min -> 0.22px negligible.
    // Catalog text-favicon radius default 0.22 (range). Native: treat <=1 as fraction (documented divergence, more sensible) — tests use 0.22 fraction.
    ggFillTop(ctx, bg, x: 0, yTop: 0, w: CGFloat(s), h: CGFloat(s), canvasH: CGFloat(s))
    if radius > 0 {
        ctx.saveGState()
        ggRoundedPathTop(ctx, x: 0, yTop: 0, w: CGFloat(s), h: CGFloat(s), r: radius, canvasH: CGFloat(s))
        ctx.clip()
        ggFillTop(ctx, bg, x: 0, yTop: 0, w: CGFloat(s), h: CGFloat(s), canvasH: CGFloat(s))
        ctx.restoreGState()
    }
    let fontSize = min(CGFloat(s) * 0.72, CGFloat(s) * 0.6)
    let font = ggFont(size: fontSize, bold: true)
    // shrink to fit width 0.9s if needed (emoji/3 chars)
    let fg = ggChromeColor(ggStr(o, "foreground", "#ffffff"))
    let baseline = CGFloat(s) / 2 - fontSize * 0.35
    ggDrawLine(ctx, label, font: font, color: fg, x: CGFloat(s) / 2, baselineY: baseline, align: "center")
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Favicon render failed.") }
    return img
}

func ggBuildICO(entries: [(size: Int, png: Data)]) -> Data {
    var out = Data()
    func u16(_ v: Int) { var le = UInt16(v).littleEndian; out.append(Data(bytes: &le, count: 2)) }
    func u32(_ v: Int) { var le = UInt32(v).littleEndian; out.append(Data(bytes: &le, count: 4)) }
    u16(0); u16(1); u16(entries.count)
    let header = 6 + entries.count * 16
    var offset = header
    for e in entries {
        out.append(UInt8(e.size == 256 ? 0 : e.size)); out.append(UInt8(e.size == 256 ? 0 : e.size))
        out.append(0); out.append(0)
        u16(1); u16(32); u32(e.png.count); u32(offset)
        offset += e.png.count
    }
    for e in entries { out.append(e.png) }
    return out
}

struct GGTextFaviconEngine: ToolEngine {
    let slug = "text-favicon"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let text = (input.text?.trimmingCharacters(in: .whitespaces).isEmpty == false ? (input.text ?? "") : ggStr(o, "text", ""))
        let big = try ggTextIconImage(text: text, size: 48, o: o, slug: slug)
        var files: [NamedBytes] = []
        let icoData = try ggBuildICO(entries: [16, 32, 48].map { sz in
            let img = try ggResizeImage(big, w: sz, h: sz)
            return (sz, try ggEncodePNG(img))
        })
        files.append(NamedBytes(name: "favicon.ico", data: icoData, typeIdentifier: "image/x-icon"))
        for sz in [16, 32, 48] {
            let img = try ggResizeImage(big, w: sz, h: sz)
            files.append(NamedBytes(name: "favicon-\(sz).png", data: try ggEncodePNG(img), typeIdentifier: "image/png"))
        }
        for (sz, name) in [(180, "apple-touch-icon.png"), (192, "android-chrome-192.png"), (512, "android-chrome-512.png")] {
            let img = try ggResizeImage(big, w: sz, h: sz)
            files.append(NamedBytes(name: name, data: try ggEncodePNG(img), typeIdentifier: "image/png"))
        }
        let previewData = try ggEncodePNG(big)
        return ToolOutput(preview: PreviewPayload(kind: .image, data: previewData, mime: "image/png", width: 48, height: 48, caption: "favicon.ico"),
                          files: files, metadata: ["icons": .number(Double(files.count)), "sizes": .string("favicon.ico, favicon-16.png, favicon-32.png, favicon-48.png")])
    }
}

func ggResizeImage(_ source: CGImage, w: Int, h: Int) throws -> CGImage {
    let ctx = try ggMakeContext(w, h)
    ggDrawImageTop(ctx, source, x: 0, yTop: 0, w: CGFloat(w), h: CGFloat(h), canvasH: CGFloat(h))
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Resize failed.") }
    return img
}

// MARK: - Font inspector / pairing (port helpers/font.ts; WOFF2 name/glyphs unavailable like web)

struct GGFontReport { var format: String; var tables: [(tag: String, offset: Int, length: Int)]; var family: String; var style: String; var glyphs: Int; var unitsPerEm: Int; var bytes: Int; var warnings: [String] }

func ggInspectFont(_ bytes: [UInt8], name: String, slug: String) throws -> GGFontReport {
    func u16(_ off: Int) -> Int { off + 1 < bytes.count ? Int(bytes[off]) << 8 | Int(bytes[off + 1]) : 0 }
    func u32(_ off: Int) -> Int { off + 3 < bytes.count ? Int(bytes[off]) << 24 | Int(bytes[off + 1]) << 16 | Int(bytes[off + 2]) << 8 | Int(bytes[off + 3]) : 0 }
    func ascii(_ start: Int, _ len: Int) -> String { String(bytes[start..<min(bytes.count, start + len)].map { Character(UnicodeScalar($0)) }) }
    guard bytes.count >= 12 else { throw ggInvalid(slug, "\"\(name)\" is too small to be a font file.") }
    let magic = ascii(0, 4)
    var format = "sfnt"; var tableStart = 0; var numTables = 0; var isWOFF = false; var isWOFF2 = false
    if magic == "wOFF" { format = "WOFF 1.0"; numTables = u16(12); tableStart = 44; isWOFF = true }
    else if magic == "wOF2" { format = "WOFF 2.0"; numTables = u16(12); tableStart = 48; isWOFF2 = true }
    else if magic == "OTTO" { format = "OpenType/CFF"; numTables = u16(4); tableStart = 12 }
    else if magic == "true" || magic == "typ1" || u32(0) == 0x00010000 { format = "TrueType"; numTables = u16(4); tableStart = 12 }
    else { throw ggInvalid(slug, "\"\(name)\" is not a recognised font file (TrueType, OpenType, WOFF or WOFF2).") }
    guard numTables > 0 && numTables <= 512 else { throw ggInvalid(slug, "\"\(name)\" has an invalid table directory.") }
    var tables: [(String, Int, Int)] = []
    var byTag: [String: (Int, Int)] = [:]
    for i in 0..<numTables {
        let entry = tableStart + i * ((isWOFF || isWOFF2) ? 20 : 16)
        guard entry + 16 <= bytes.count else { throw ggInvalid(slug, "\"\(name)\" has a truncated table directory.") }
        let tag = ascii(entry, 4)
        let offset: Int, length: Int
        if isWOFF || isWOFF2 { offset = u32(entry + 12); length = u32(entry + 8) }
        else { offset = u32(entry + 8); length = u32(entry + 12) }
        tables.append((tag, offset, length)); byTag[tag] = (offset, length)
    }
    var warnings: [String] = []
    if isWOFF2 { warnings.append("WOFF2 tables are Brotli-compressed; names and glyph count are read from the directory only.") }
    var family = "unknown", style = "regular"
    if let nt = byTag["name"], nt.0 + 6 <= bytes.count, !isWOFF2 {
        let count = u16(nt.0 + 2)
        let stringOffset = nt.0 + u16(nt.0 + 4)
        for i in 0..<min(count, 400) {
            let record = nt.0 + 6 + i * 12
            if record + 12 > bytes.count { break }
            let platform = u16(record), nameId = u16(record + 6), length = u16(record + 8), offset = u16(record + 10)
            if (nameId == 1 || nameId == 2 || nameId == 4 || nameId == 6) && platform == 3 {
                let start = stringOffset + offset
                var text = ""
                var j = 0
                while j < length {
                    if start + j + 1 >= bytes.count { break }
                    text.append(Character(UnicodeScalar(u16(start + j)) ?? " "))
                    j += 2
                }
                if nameId == 1, !text.isEmpty { family = text }
                if (nameId == 2 || nameId == 4 || nameId == 6), !text.isEmpty { style = text }
            }
        }
    } else if !isWOFF2 {
        warnings.append("No name table found; family and style could not be read.")
    }
    var glyphs = 0
    if let maxp = byTag["maxp"], maxp.0 + 4 <= bytes.count, !isWOFF2 { glyphs = u16(maxp.0 + 4) }
    var units = 1000
    if let head = byTag["head"], head.0 + 20 <= bytes.count, !isWOFF2 { units = u16(head.0 + 18) }
    return GGFontReport(format: format, tables: tables, family: family, style: style, glyphs: glyphs, unitsPerEm: units, bytes: bytes.count, warnings: warnings)
}

struct GGFontInspectorEngine: ToolEngine {
    let slug = "font-inspector"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        guard let file = input.files.first else { throw ggInvalid(slug, "Upload a .ttf, .otf, .woff or .woff2 font file to inspect it.") }
        let report = try ggInspectFont([UInt8](file.data), name: file.name, slug: slug)
        var lines = ["File: \(file.name)", "Format: \(report.format)", "Family: \(report.family)", "Style: \(report.style)", "Glyphs: \(report.glyphs == 0 ? "unavailable" : String(report.glyphs))", "Units per em: \(report.unitsPerEm)", "Bytes: \(report.bytes)", "Tables: \(report.tables.map { $0.tag }.joined(separator: ", "))"]
        if !report.warnings.isEmpty { lines.append("Warnings: \(report.warnings.joined(separator: "; "))") }
        let text = lines.joined(separator: "\n")
        var out = ggTextOutput(text, metadata: ["format": .string(report.format), "glyphs": .number(Double(report.glyphs)), "bytes": .number(Double(report.bytes)), "family": .string(report.family)])
        out.preview = PreviewPayload(kind: .text, text: text, caption: report.family)
        return out
    }
}
struct GGFontPairingEngine: ToolEngine {
    let slug = "font-pairing"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        // Catalog preset mode=pairing. index option is select with string values; web uses Number(options.index).
        let idxStr = ggStr(o, "index", "")
        var pairs = ggFontPairs
        if let idx = Int(idxStr), idx >= 0 && idx < ggFontPairs.count { pairs = [ggFontPairs[idx]] }
        else if let n = ggNumOpt(o, "index"), n >= 0 && n < Double(ggFontPairs.count) { pairs = [ggFontPairs[Int(n)]] }
        let text = pairs.map { "\($0.mood)\n\($0.css)\n" }.joined(separator: "\n")
        return ggTextOutput(text, metadata: ["pairs": .number(Double(pairs.count))])
    }
}

// MARK: - GIF maker (CGImageDestination com.compuserve.gif + delay dict; probe-verified)

struct GGGifMakerEngine: ToolEngine {
    let slug = "gif-maker"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        guard input.files.count >= 2 else { throw ggInvalid(slug, "Add at least two frames to make a GIF.") }
        if input.files.count > 600 { throw ggInvalid(slug, "GIF maker accepts at most 600 frames.") }
        let delayMs = ggNum(o, "delay", 200, 20, 10000)
        var images: [CGImage] = []
        for f in input.files { images.append(try ggDecodeImage(f.data, slug: slug)) }
        let w = images[0].width, h = images[0].height
        // Resize all to first frame size (web gifenc requires same dims)
        let frames = try images.map { img -> CGImage in img.width == w && img.height == h ? img : try ggResizeImage(img, w: w, h: h) }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, frames.count, nil) else {
            throw EngineError.unsupported(slug: slug, reason: "codec: GIF encoding is unavailable in ImageIO on this platform.")
        }
        let loop = ggBool(o, "loop", true) ? 0 : 1
        let destProps: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loop] as CFDictionary]
        CGImageDestinationSetProperties(dest, destProps as CFDictionary)
        let delaySec = delayMs / 1000.0
        let frameProps: [CFString: Any] = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delaySec, kCGImagePropertyGIFUnclampedDelayTime: delaySec] as CFDictionary]
        for fr in frames { CGImageDestinationAddImage(dest, fr, frameProps as CFDictionary) }
        guard CGImageDestinationFinalize(dest) else {
            throw EngineError.unsupported(slug: slug, reason: "codec: GIF encoding failed in ImageIO (probed: com.compuserve.gif with delay dictionary).")
        }
        let gifData = Data(data)
        guard gifData.count > 6, gifData[0] == 0x47, gifData[1] == 0x49, gifData[2] == 0x46 else {
            throw EngineError.unsupported(slug: slug, reason: "codec: GIF encoding failed in ImageIO (probed: com.compuserve.gif with delay dictionary).")
        }
        return ToolOutput(preview: PreviewPayload(kind: .image, data: gifData, mime: "image/gif", width: w, height: h, caption: "\(frames.count) frames"),
                          files: [NamedBytes(name: "animation.gif", data: gifData, typeIdentifier: "image/gif")],
                          metadata: ["frames": .number(Double(frames.count)), "delay": .number(delayMs), "width": .number(Double(w)), "height": .number(Double(h))])
    }
}

// MARK: - Color blindness simulator (palette mode per catalog; image mode if file present)

struct GGColorBlindnessEngine: ToolEngine {
    let slug = "color-blindness-simulator"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let type = ggStr(o, "type", "deuteranopia")
        guard ggCBTypes.contains(type) else { throw ggInvalid(slug, "Unknown colour-vision type \"\(type)\". Use \(ggCBTypes.joined(separator: ", ")).") }
        if let file = input.files.first, ggStr(o, "mode", "palette") != "palette" {
            let img = try ggDecodeImage(file.data, slug: slug)
            let m = ggCBMatrix(type)
            let outImg = try ggApplyPixels(img) { bytes in
                var b = bytes
                for i in stride(from: 0, to: b.count, by: 4) {
                    let r = Double(b[i]), g = Double(b[i + 1]), bl = Double(b[i + 2])
                    b[i] = UInt8(ggClamp(ggRoundHalfUp(m[0][0] * r + m[0][1] * g + m[0][2] * bl), 0, 255))
                    b[i + 1] = UInt8(ggClamp(ggRoundHalfUp(m[1][0] * r + m[1][1] * g + m[1][2] * bl), 0, 255))
                    b[i + 2] = UInt8(ggClamp(ggRoundHalfUp(m[2][0] * r + m[2][1] * g + m[2][2] * bl), 0, 255))
                }
                return b
            }
            let base = (file.name as NSString).deletingPathExtension
            return try ggImageOutput(slug: slug, image: outImg, name: "\(base)-\(type).png", metadata: ["type": .string(type)])
        }
        let raw = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ggInvalid(slug, "Enter one colour per line, for example #ff6b6b, rgb(40,90,200).") }
        let colors = raw.components(separatedBy: CharacterSet(charactersIn: "\n,;")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !colors.isEmpty && colors.count <= 40 else { throw ggInvalid(slug, "Enter between 1 and 40 colours.") }
        let rows = colors.map { "\(ggRGBHex(ggParseColor($0))) -> \(ggRGBHex(ggSimulateColor($0, type)))" }
        let text = rows.joined(separator: "\n")
        return ggTextOutput(text, metadata: ["type": .string(type), "colors": .number(Double(colors.count))])
    }
}

// MARK: - Image optimizer (web image-compress; webp preset -> codec unsupported, jpeg/png options honoured)

struct GGImageOptimizerEngine: ToolEngine {
    let slug = "image-optimizer"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let file = try ggFirstFile(input, slug: slug)
        let formatOpt = ggStr(o, "format", "webp").lowercased()
        let qualityRaw = ggNumOpt(o, "quality") ?? 80
        let quality = qualityRaw > 1 ? qualityRaw / 100 : qualityRaw
        let q = ggClamp(quality == 0 ? 0.82 : quality, 0.01, 1)
        if formatOpt == "webp" {
            throw EngineError.unsupported(slug: slug, reason: "codec: WebP encoding is unavailable in ImageIO on this platform (probes.md). Choose JPEG or PNG.")
        }
        var img = try ggDecodeImage(file.data, slug: slug)
        if let maxDim = ggNumOpt(o, "maxDimension"), maxDim > 0 {
            let longest = max(img.width, img.height)
            if Double(longest) > maxDim {
                let s = maxDim / Double(longest)
                img = try ggResizeImage(img, w: max(1, Int(ggRoundHalfUp(Double(img.width) * s))), h: max(1, Int(ggRoundHalfUp(Double(img.height) * s))))
            }
        }
        // formatOpt "same" -> keep PNG if source PNG else JPEG. Source detected by magic bytes.
        var fmt = formatOpt
        if fmt == "same" || fmt.isEmpty {
            let isPNG = file.data.count > 4 && file.data[0] == 0x89 && file.data[1] == 0x50
            fmt = isPNG ? "png" : "jpeg"
        }
        if fmt == "jpg" { fmt = "jpeg" }
        guard ["png", "jpeg"].contains(fmt) else {
            throw EngineError.unsupported(slug: slug, reason: "codec: format \"\(fmt)\" encoding is unavailable. Choose JPEG or PNG.")
        }
        let data = try ggEncode(img, format: fmt, quality: q)
        // Never return larger than original for single file (web keeps original).
        if data.count >= file.data.count {
            return ToolOutput(preview: PreviewPayload(kind: .image, data: file.data, mime: fmt == "png" ? "image/png" : "image/jpeg", width: img.width, height: img.height, caption: file.name),
                              files: [file], metadata: ["originalBytes": .number(Double(file.data.count)), "compressedBytes": .number(Double(file.data.count)), "percentOfOriginal": .number(100), "quality": .number(q), "format": .string(fmt)],
                              notice: "Original is already smaller. The original file is returned unchanged.")
        }
        let base = (file.name as NSString).deletingPathExtension
        let ext = fmt == "jpeg" ? "jpg" : fmt
        let ratio = Double(Int(ggRoundHalfUp(Double(data.count) / Double(max(1, file.data.count)) * 100)))
        return ToolOutput(preview: PreviewPayload(kind: .image, data: data, mime: fmt == "png" ? "image/png" : "image/jpeg", width: img.width, height: img.height, caption: "\(base)-compressed.\(ext)"),
                          files: [NamedBytes(name: "\(base)-compressed.\(ext)", data: data, typeIdentifier: fmt == "png" ? "image/png" : "image/jpeg")],
                          metadata: ["originalBytes": .number(Double(file.data.count)), "compressedBytes": .number(Double(data.count)), "percentOfOriginal": .number(ratio), "quality": .number(q), "format": .string(fmt)])
    }
}

// MARK: - Watermark / text-to-image (system bold font; Impact/Arial unavailable — gap in notice)

func ggDrawOnImageCopy(_ source: CGImage, slug: String, draw: (CGContext, CGFloat, CGFloat) throws -> Void) throws -> CGImage {
    let ctx = try ggMakeContext(source.width, source.height)
    ggDrawImageTop(ctx, source, x: 0, yTop: 0, w: CGFloat(source.width), h: CGFloat(source.height), canvasH: CGFloat(source.height))
    try draw(ctx, CGFloat(source.width), CGFloat(source.height))
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Render failed.") }
    return img
}

struct GGAddTextEngine: ToolEngine {
    let slug = "add-text-to-image"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let file = try ggFirstFile(input, slug: slug)
        let text = ggStr(o, "text", ggStr(o, "watermark", "")).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw ggInvalid(slug, "Enter watermark text.") }
        let source = try ggDecodeImage(file.data, slug: slug)
        let W = CGFloat(source.width), H = CGFloat(source.height)
        let fontSize = CGFloat(ggNum(o, "fontSize", max(20, Double(W) * 0.055), 1, 2000))
        let img = try ggDrawOnImageCopy(source, slug: slug) { ctx, _, _ in
            let bgStr = ggStr(o, "background", "")
            ggDrawTextOverlay(ctx, canvasW: W, canvasH: H, text: text,
                              position: ggStr(o, "position", "bottom"),
                              x: ggNumOpt(o, "x").map { CGFloat($0) }, y: ggNumOpt(o, "y").map { CGFloat($0) },
                              fontSize: fontSize, color: ggChromeColor(ggStr(o, "color", "#ffffff")),
                              strokeColor: ggChromeColor(ggStr(o, "strokeColor", "#111111")), strokeWidth: CGFloat(ggNum(o, "strokeWidth", 1, 0, 100)),
                              bold: ggBool(o, "bold", true), uppercase: ggBool(o, "uppercase", true),
                              background: bgStr.isEmpty ? nil : ggChromeColor(bgStr), backgroundAlpha: ggNum(o, "backgroundOpacity", 0.7, 0, 1),
                              opacity: ggNum(o, "opacity", 1, 0, 1), rotationDeg: ggNum(o, "rotation", 0, -360, 360))
        }
        let base = (file.name as NSString).deletingPathExtension
        return try ggImageOutput(slug: slug, image: img, name: "\(base)-text.png", metadata: ["text": .string(text), "mode": .string("text")], notice: "System bold font is used; Impact/Arial metrics differ from web.")
    }
}

struct GGMemeEngine: ToolEngine {
    let slug: String // meme-generator or add-caption
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let file = try ggFirstFile(input, slug: slug)
        let source = try ggDecodeImage(file.data, slug: slug)
        let W = CGFloat(source.width), H = CGFloat(source.height)
        let isCaption = slug == "add-caption" || ggStr(o, "mode", "") == "caption"
        let base = (file.name as NSString).deletingPathExtension
        if isCaption {
            let caption = ggStr(o, "caption", ggStr(o, "text", "")).trimmingCharacters(in: .whitespaces)
            guard !caption.isEmpty else { throw ggInvalid(slug, "Enter a caption.") }
            let fontSize = CGFloat(ggNum(o, "fontSize", max(18, Double(H) * 0.05), 1, 2000))
            let img = try ggDrawOnImageCopy(source, slug: slug) { ctx, _, _ in
                ggDrawTextOverlay(ctx, canvasW: W, canvasH: H, text: caption, position: ggStr(o, "position", "bottom"),
                                  fontSize: fontSize, color: ggChromeColor(ggStr(o, "color", "#ffffff")),
                                  strokeColor: ggChromeColor(ggStr(o, "strokeColor", "#111111")), strokeWidth: CGFloat(ggNum(o, "strokeWidth", Double(H) * 0.008, 0, 100)),
                                  bold: ggBool(o, "bold", true), uppercase: false,
                                  background: ggChromeColor(ggStr(o, "background", "#111827")), backgroundAlpha: ggNum(o, "backgroundOpacity", 0.85, 0, 1))
            }
            return try ggImageOutput(slug: slug, image: img, name: "\(base)-caption.png", metadata: ["mode": .string("caption")], notice: "System heavy font is used; Impact is unavailable on iOS (visual gap).")
        }
        let top = ggStr(o, "topText", ggStr(o, "top", ""))
        let bottom = ggStr(o, "bottomText", ggStr(o, "bottom", ""))
        guard !top.trimmingCharacters(in: .whitespaces).isEmpty || !bottom.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw ggInvalid(slug, "Enter top and/or bottom meme text.")
        }
        let fontSize = CGFloat(ggNum(o, "fontSize", max(28, Double(H) * 0.08), 1, 2000))
        let img = try ggDrawOnImageCopy(source, slug: slug) { ctx, _, _ in
            if !top.trimmingCharacters(in: .whitespaces).isEmpty {
                ggDrawTextOverlay(ctx, canvasW: W, canvasH: H, text: top, position: "top", fontSize: fontSize,
                                  color: ggChromeColor(ggStr(o, "color", "#ffffff")), strokeColor: ggChromeColor(ggStr(o, "strokeColor", "#111111")),
                                  strokeWidth: CGFloat(ggNum(o, "strokeWidth", Double(H) * 0.008, 0, 100)), bold: ggBool(o, "bold", true), uppercase: true)
            }
            if !bottom.trimmingCharacters(in: .whitespaces).isEmpty {
                ggDrawTextOverlay(ctx, canvasW: W, canvasH: H, text: bottom, position: "bottom", fontSize: fontSize,
                                  color: ggChromeColor(ggStr(o, "color", "#ffffff")), strokeColor: ggChromeColor(ggStr(o, "strokeColor", "#111111")),
                                  strokeWidth: CGFloat(ggNum(o, "strokeWidth", Double(H) * 0.008, 0, 100)), bold: ggBool(o, "bold", true), uppercase: true)
            }
        }
        return try ggImageOutput(slug: slug, image: img, name: "\(base)-meme.png", metadata: ["mode": .string("meme")], notice: "System heavy font is used; Impact is unavailable on iOS (visual gap).")
    }
}

// MARK: - Placeholder image (web placeholder-image.ts)

struct GGPlaceholderEngine: ToolEngine {
    let slug = "placeholder-image"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let width = Int(ggClamp(ggRoundHalfUp(ggNum(o, "width", 1200, 1, 16384)), 1, 16384))
        let height = Int(ggClamp(ggRoundHalfUp(ggNum(o, "height", 630, 1, 16384)), 1, 16384))
        let label = String(ggStr(o, "text", "\(width) × \(height)").prefix(80))
        let background = ggStr(o, "background", "#e9e5dc")
        let colorStr = ggStr(o, "color", "#2a3542")
        let formatRaw = ggStr(o, "format", "png").lowercased()
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
        if formatRaw == "svg" {
            let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\"><rect width=\"100%\" height=\"100%\" fill=\"\(esc(background))\"/><text x=\"50%\" y=\"50%\" text-anchor=\"middle\" dominant-baseline=\"middle\" font-family=\"sans-serif\" font-size=\"\(max(12, Int(ggRoundHalfUp(Double(width) / 18))))\" fill=\"\(esc(colorStr))\">\(esc(label))</text></svg>"
            return ToolOutput(text: svg, preview: PreviewPayload(kind: .html, html: svg, data: Data(svg.utf8), mime: "image/svg+xml"),
                              files: [NamedBytes(name: "placeholder-\(width)x\(height).svg", data: Data(svg.utf8), typeIdentifier: "image/svg+xml")],
                              metadata: ["width": .number(Double(width)), "height": .number(Double(height)), "format": .string("svg")])
        }
        let fmt = formatRaw == "jpg" ? "jpeg" : formatRaw
        guard ["png", "jpeg"].contains(fmt) else {
            throw EngineError.unsupported(slug: slug, reason: "codec: format \"\(formatRaw)\" is not supported. Use png, jpeg or svg.")
        }
        let ctx = try ggMakeContext(width, height)
        let W = CGFloat(width), H = CGFloat(height)
        ggFillTop(ctx, ggChromeColor(background), x: 0, yTop: 0, w: W, h: H, canvasH: H)
        ctx.saveGState(); ctx.setAlpha(0.12); ctx.setStrokeColor(ggChromeColor(colorStr)); ctx.setLineWidth(CGFloat(max(1.0, W / 400)))
        var x: CGFloat = 0
        while x < W { let y = H - 0; ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: H)); _ = y; ctx.strokePath(); x += max(40, W / 16) }
        var yTop: CGFloat = 0
        while yTop < H { let y = H - yTop; ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: W, y: y)); ctx.strokePath(); yTop += max(40, H / 16) }
        ctx.restoreGState()
        let fontSize = CGFloat(max(12, Int(ggRoundHalfUp(Double(min(width, height)) / 8))))
        let font = ggFont(size: fontSize, bold: true)
        ggDrawLine(ctx, label, font: font, color: ggChromeColor(colorStr), x: W / 2, baselineY: H / 2 - fontSize * 0.35, align: "center")
        guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Placeholder render failed.") }
        let quality = ggNum(o, "quality", 0.95, 0.01, 1)
        let ext = fmt == "jpeg" ? "jpg" : fmt
        return try ggImageOutput(slug: slug, image: img, name: "placeholder-\(width)x\(height).\(ext)", format: fmt, quality: quality, metadata: ["format": .string(fmt)])
    }
}
