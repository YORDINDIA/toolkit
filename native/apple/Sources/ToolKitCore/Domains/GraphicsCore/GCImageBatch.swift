import Foundation
import ImageIO
import CoreGraphics
import CoreText
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Batch images (folder arrives as files[])

func gcBatchImages(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: 1000)
    // Web default is WebP; ImageIO cannot encode it, so an explicit/default WebP request is
    // rejected up-front rather than mislabeled. Pass format=png/jpeg to process.
    let format: GCImageFormat = {
        let raw = gcOptString(input, "format", "webp").lowercased()
        if raw == "webp" || raw.isEmpty { return .webp }
        return GCImageFormat.parse(raw, fallback: .png)
    }()
    try gcAssertEncodable(format, slug: slug)
    let quality = gcQuality(input, 0.85)
    let hasW = gcHas(input, "width") && gcOptDouble(input, "width", 0) > 0
    let hasH = gcHas(input, "height") && gcOptDouble(input, "height", 0) > 0
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        var decoded = try gcDecode(file, slug: slug)
        if hasW {
            let tw = Int(gcOptDouble(input, "width", 0).rounded())
            let th = hasH ? Int(gcOptDouble(input, "height", 0).rounded())
                          : max(1, Int((Double(decoded.height) * Double(tw) / Double(decoded.width)).rounded()))
            let resized = try gcResize(decoded.image, targetW: tw, targetH: th, mode: "cover",
                                       background: GCImageRGB(r: 255, g: 255, b: 255), slug: slug)
            decoded = GCImageDecoded(image: resized, rawWidth: tw, rawHeight: th, orientation: 1,
                                     properties: [:], format: decoded.format, name: file.name, data: file.data)
        }
        let data = try gcEncode(decoded.image, format: format, quality: quality,
                                background: GCImageRGB(r: 255, g: 255, b: 255), slug: slug)
        outputs.append(("\(gcBaseName(file.name))-processed.\(format.ext)", data, format))
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Processed \(i + 1)/\(files.count)")
    }
    let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
    var outFiles = [NamedBytes(name: "processed-images.zip", data: zip, typeIdentifier: "public.zip")]
    outFiles.append(contentsOf: outputs.map { gcNamedFile($0.name, data: $0.data, format: $0.format) })
    let first = outputs[0]
    return ToolOutput(preview: PreviewPayload(kind: .image, data: first.data, mime: format.mime, caption: first.name),
                      files: outFiles,
                      metadata: ["images": .number(Double(outputs.count)), "format": .string(format.rawValue),
                                 "quality": .number(quality), "zipBytes": .number(Double(zip.count))])
}

// MARK: - Contact sheet

func gcContactSheet(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: 500)
    var images: [CGImage] = []
    for (i, f) in files.enumerated() {
        try gcCheckCancelled(progress)
        images.append(try gcDecode(f, slug: slug).image)
        await progress.report(Double((i + 1) * 20 / files.count), "Loaded \(i + 1)/\(files.count)")
    }
    let columns = gcClampInt(gcOptDouble(input, "columns", 4), 1, 20)
    let captions: [String]? = input.options.bool("captions", default: true) ? files.map(\.name) : nil
    let maxCellRaw = gcHas(input, "cellSize") ? gcOptDouble(input, "cellSize", 360) : gcOptDouble(input, "maxCell", 360)
    let sheet = try gcCombineGrid(images: images, columns: columns,
                                  gap: gcClampInt(gcOptDouble(input, "gap", 12), 0, 100),
                                  padding: gcClampInt(gcOptDouble(input, "padding", 16), 0, 100),
                                  background: gcColorOpt(input, "background", "#f7f4ed"),
                                  captions: captions,
                                  fontSize: gcClampInt(gcOptDouble(input, "fontSize", 16), 6, 100),
                                  textColor: gcColorOpt(input, "textColor", "#202733"),
                                  maxCell: gcClampInt(maxCellRaw, 40, 4000), slug: slug)
    let format = gcFormatOpt(input, .png)
    let data = try gcEncode(sheet, format: format, quality: gcQuality(input, 1), slug: slug)
    await progress.report(100, "Done")
    return gcImageOutput(data: data, format: format, name: "contact-sheet.\(format.ext)", width: sheet.width, height: sheet.height,
                         metadata: ["images": .number(Double(images.count)), "columns": .number(Double(columns)),
                                    "rows": .number(Double((images.count + columns - 1) / columns)),
                                    "width": .number(Double(sheet.width)), "height": .number(Double(sheet.height))])
}

// MARK: - Sprite sheet

func gcSpriteSheet(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: 400)
    var images: [CGImage] = []
    for (i, f) in files.enumerated() {
        try gcCheckCancelled(progress)
        images.append(try gcDecode(f, slug: slug).image)
        await progress.report(Double(20 + (i + 1) * 60 / files.count), "Packed \(i + 1)/\(files.count)")
    }
    let defaultCols = Int(ceil(sqrt(Double(images.count))))
    let columns = gcClampInt(gcHas(input, "columns") ? gcOptDouble(input, "columns", Double(defaultCols)) : Double(defaultCols), 1, 100)
    let padding = gcClampInt(gcOptDouble(input, "padding", 0), 0, 100)
    let cellW = (images.map(\.width).max() ?? 1) + padding * 2
    let cellH = (images.map(\.height).max() ?? 1) + padding * 2
    let rows = (images.count + columns - 1) / columns
    let sheetW = cellW * columns, sheetH = cellH * rows
    try gcCheckPixelCap(sheetW, sheetH, slug: slug, name: "sprite-sheet.png")
    let ctx = try gcDrawingContext(width: sheetW, height: sheetH, slug: slug, background: nil)
    struct Frame { var x: Int; var y: Int; var w: Int; var h: Int }
    var frames: [(String, Frame)] = []
    for (i, img) in images.enumerated() {
        let col = i % columns, row = i / columns
        let x = col * cellW + padding, yTop = row * cellH + padding
        let bottomY = sheetH - yTop - img.height
        ctx.draw(img, in: CGRect(x: x, y: bottomY, width: img.width, height: img.height))
        frames.append((gcBaseName(files[i].name), Frame(x: x, y: yTop, w: img.width, h: img.height)))
    }
    let sheet = try gcFinish(ctx, slug: slug)
    let png = try gcEncode(sheet, format: .png, slug: slug)
    let prefix = gcOptString(input, "className", "sprite")
    func cssName(_ s: String) -> String {
        String(s.map { ch -> Character in (ch.isLetter || ch.isNumber || ch == "_" || ch == "-") ? ch : "-" })
    }
    let css = frames.map { (name, f) in
        ".\(prefix)-\(cssName(name)){width:\(f.w)px;height:\(f.h)px;background-image:url('sprite-sheet.png');background-position:-\(f.x)px -\(f.y)px;}"
    }.joined(separator: "\n")
    func jsonEsc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
    let framesJSON = frames.map { "\"\(jsonEsc($0.0))\": {\"x\": \($0.1.x), \"y\": \($0.1.y), \"width\": \($0.1.w), \"height\": \($0.1.h)}" }.joined(separator: ", ")
    let json = "{\"meta\": {\"image\": \"sprite-sheet.png\", \"size\": {\"w\": \(sheetW), \"h\": \(sheetH)}, \"scale\": 1}, \"frames\": {\(framesJSON)}}"
    await progress.report(100, "Done")
    return ToolOutput(preview: PreviewPayload(kind: .image, data: png, mime: "image/png", width: sheetW, height: sheetH, caption: "\(images.count) sprites"),
                      files: [gcNamedFile("sprite-sheet.png", data: png, format: .png),
                              NamedBytes(name: "sprite-sheet.css", data: Data(css.utf8), typeIdentifier: "public.css"),
                              NamedBytes(name: "sprite-sheet.json", data: Data(json.utf8), typeIdentifier: "public.json")],
                      metadata: ["images": .number(Double(images.count)), "columns": .number(Double(columns)),
                                 "rows": .number(Double(rows)), "width": .number(Double(sheetW)), "height": .number(Double(sheetH))])
}

// MARK: - Favicon / ICO / app icons

func gcIconCanvas(source: CGImage, size: Int, background: GCImageRGB, radiusFraction: Double, slug: String) throws -> CGImage {
    let s = max(1, min(1024, size))
    let ctx = try gcDrawingContext(width: s, height: s, slug: slug, background: nil)
    let radius = min(CGFloat(s) / 2, max(0, CGFloat(radiusFraction) * CGFloat(s)))
    ctx.saveGState()
    if radius > 0 {
        gcRoundedRectPath(ctx, x: 0, y: 0, w: CGFloat(s), h: CGFloat(s), r: radius)
        ctx.clip()
    }
    ctx.setFillColor(background.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    let padding = min(CGFloat(s) * 0.35, CGFloat(s) * 0.14)
    let inner = CGFloat(s) - padding * 2
    ctx.interpolationQuality = .high
    ctx.draw(source, in: CGRect(x: padding, y: padding, width: inner, height: inner))
    ctx.restoreGState()
    return try gcFinish(ctx, slug: slug)
}

func gcTextIconCanvas(text: String, size: Int, background: GCImageRGB, foreground: GCImageRGB, radiusFraction: Double, slug: String) throws -> CGImage {
    let label = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(3))
    guard !label.isEmpty else { throw gcInvalid(slug, "Enter a letter, initials or emoji for the favicon.") }
    let s = max(16, min(1024, size))
    let ctx = try gcDrawingContext(width: s, height: s, slug: slug, background: nil)
    let radius = min(CGFloat(s) / 2, max(0, CGFloat(radiusFraction) * CGFloat(s)))
    ctx.saveGState()
    if radius > 0 {
        gcRoundedRectPath(ctx, x: 0, y: 0, w: CGFloat(s), h: CGFloat(s), r: radius)
        ctx.clip()
    }
    ctx.setFillColor(background.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    ctx.restoreGState()
    let fontSize = min(CGFloat(s) * 0.72, max(8, CGFloat(s) * 0.6))
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
    let attr = CFAttributedStringCreate(nil, label as CFString, [kCTFontAttributeName: font, kCTForegroundColorAttributeName: foreground.cgColor] as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attr)
    let textW = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    gcDrawTextLine(ctx, text: label, x: (CGFloat(s) - textW) / 2, topY: (CGFloat(s) - CGFloat(fontSize)) / 2,
                   canvasH: CGFloat(s), fontSize: fontSize, color: foreground)
    return try gcFinish(ctx, slug: slug)
}

/// Hand-written ICO container with PNG payloads (web parity).
func gcBuildICO(sizes: [Int], source: CGImage, slug: String) throws -> Data {
    let unique = Array(Set(sizes.map { max(1, min(256, $0)) })).sorted()
    guard !unique.isEmpty else { throw gcInvalid(slug, "Generate at least one icon size.") }
    var payloads: [Data] = []
    for size in unique {
        let img: CGImage
        if size == source.width && size == source.height { img = source }
        else { img = try gcResize(source, targetW: size, targetH: size, mode: "stretch", background: GCImageRGB(r: 0, g: 0, b: 0), slug: slug) }
        payloads.append(try gcEncode(img, format: .png, slug: slug))
    }
    var out = Data()
    gcAppendLE16(&out, 0); gcAppendLE16(&out, 1); gcAppendLE16(&out, UInt16(unique.count))
    var offset = 6 + unique.count * 16
    for (i, size) in unique.enumerated() {
        let byte: UInt8 = size == 256 ? 0 : UInt8(size)
        out.append(byte); out.append(byte); out.append(0); out.append(0)
        gcAppendLE16(&out, 1); gcAppendLE16(&out, 32)
        gcAppendLE32(&out, UInt32(payloads[i].count))
        gcAppendLE32(&out, UInt32(offset))
        offset += payloads[i].count
    }
    for p in payloads { out.append(p) }
    return out
}

func gcFaviconTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let sourceMode: String = {
        if gcHas(input, "source") { return gcOptString(input, "source").lowercased() }
        if slug == "app-icon-generator" { return "app" }
        if slug == "image-to-ico" { return "file" }
        return input.files.isEmpty ? "text" : "logo"
    }()
    let background = gcParseColor(gcOptString(input, "background", "#151922"), fallback: GCImageRGB(r: 21, g: 25, b: 34))
    let foreground = gcColorOpt(input, "foreground", "#ffffff")
    var radiusFraction = gcOptDouble(input, "radius", 0.22)
    if radiusFraction > 1 { radiusFraction = radiusFraction / 100 } // tolerate 0-100 ranges
    radiusFraction = min(1, max(0, radiusFraction))

    var sourceImage: CGImage?
    if let first = input.files.first, !first.data.isEmpty {
        sourceImage = try gcDecode(first, slug: slug).image
    }
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    if sourceMode == "app" {
        guard let sourceImage else { throw gcInvalid(slug, "Upload a logo or enter a letter, initials or emoji to build a favicon.") }
        let iosSizes = [20, 29, 40, 60, 76, 84, 1024]
        let androidSizes = [48, 72, 96, 144, 192, 512]
        for size in iosSizes + androidSizes {
            try gcCheckCancelled(progress)
            let icon = try gcIconCanvas(source: sourceImage, size: size, background: background, radiusFraction: radiusFraction, slug: slug)
            let data = try gcEncode(icon, format: .png, slug: slug)
            outputs.append(("icon-\(size)x\(size).png", data, .png))
        }
    } else if sourceMode == "file" {
        guard let sourceImage else { throw gcInvalid(slug, "Upload a logo or enter a letter, initials or emoji to build a favicon.") }
        let ico = try gcBuildICO(sizes: [16, 32, 48, 64, 128, 256], source: sourceImage, slug: slug)
        outputs.append(("favicon.ico", ico, .ico))
    } else {
        // logo (favicon-generator with an upload) or text mode.
        let icon48: CGImage
        if let sourceImage {
            icon48 = try gcIconCanvas(source: sourceImage, size: 48, background: background, radiusFraction: radiusFraction, slug: slug)
        } else {
            icon48 = try gcTextIconCanvas(text: input.text ?? "", size: 48, background: background, foreground: foreground, radiusFraction: radiusFraction, slug: slug)
        }
        let ico = try gcBuildICO(sizes: [16, 32, 48], source: icon48, slug: slug)
        outputs.append(("favicon.ico", ico, .ico))
        for size in [16, 32, 48] {
            try gcCheckCancelled(progress)
            let icon: CGImage
            if let sourceImage { icon = try gcIconCanvas(source: sourceImage, size: size, background: background, radiusFraction: radiusFraction, slug: slug) }
            else { icon = try gcTextIconCanvas(text: input.text ?? "", size: size, background: background, foreground: foreground, radiusFraction: radiusFraction, slug: slug) }
            outputs.append(("favicon-\(size).png", try gcEncode(icon, format: .png, slug: slug), .png))
        }
        for (size, name) in [(180, "apple-touch-icon.png"), (192, "android-chrome-192.png"), (512, "android-chrome-512.png")] {
            try gcCheckCancelled(progress)
            let icon: CGImage
            if let sourceImage { icon = try gcIconCanvas(source: sourceImage, size: size, background: background, radiusFraction: radiusFraction, slug: slug) }
            else { icon = try gcTextIconCanvas(text: input.text ?? "", size: size, background: background, foreground: foreground, radiusFraction: radiusFraction, slug: slug) }
            outputs.append((name, try gcEncode(icon, format: .png, slug: slug), .png))
        }
    }
    let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
    var files = outputs.map { gcNamedFile($0.name, data: $0.data, format: $0.format) }
    files.append(NamedBytes(name: "icons.zip", data: zip, typeIdentifier: "public.zip"))
    let first = outputs[0]
    await progress.report(100, "Done")
    return ToolOutput(preview: PreviewPayload(kind: .image, data: first.data, mime: first.format.mime, caption: first.name),
                      files: files,
                      metadata: ["source": .string(sourceMode), "icons": .number(Double(outputs.count)),
                                 "sizes": .string(outputs.map(\.name).joined(separator: ", "))])
}

// MARK: - GIF frames extraction

func gcGifFrames(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let frames = try gcDecodeAllFrames(file, slug: slug)
    var outputs: [(name: String, data: Data)] = []
    var delays: [String] = []
    for (i, frame) in frames.enumerated() {
        try gcCheckCancelled(progress)
        let png = try gcEncode(frame.image, format: .png, slug: slug)
        outputs.append((String(format: "frame-%03d.png", i + 1), png))
        if let gif = frame.properties[kCGImagePropertyGIFDictionary as String] as? [String: Any],
           let delay = gif[kCGImagePropertyGIFDelayTime as String] as? NSNumber {
            delays.append(String(describing: delay.doubleValue))
        } else { delays.append("0") }
        await progress.report(Double(60 + (i + 1) * 35 / frames.count), "Frame \(i + 1)/\(frames.count)")
    }
    let zip = try gcBuildZip(outputs, slug: slug)
    let first = outputs[0]
    return ToolOutput(preview: PreviewPayload(kind: .image, data: first.data, mime: "image/png", width: frames[0].image.width, height: frames[0].image.height, caption: first.name),
                      files: [NamedBytes(name: "gif-frames.zip", data: zip, typeIdentifier: "public.zip")],
                      metadata: ["frames": .number(Double(frames.count)), "delays": .string(delays.joined(separator: ","))])
}

// MARK: - SVG

struct GCImageSVGReport {
    var valid: Bool
    var error: String?
    var warnings: [String]
    var removed: [String]
    var width: Int
    var height: Int
    var elements: [String: Int]
    var sanitized: String
}

func gcSVGLength(_ s: String?) -> Int {
    guard let s, let v = Double(s), v > 0 else { return 0 }
    return Int(v.rounded())
}

func gcSVGDimensions(_ source: String) -> (Int, Int) {
    let head = String(source.prefix(4096))
    func match(_ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
              let r = Range(m.range(at: 1), in: head) else { return nil }
        return String(head[r])
    }
    let w = gcSVGLength(match(#"\bwidth\s*=\s*["']([\d.]+)"#))
    let h = gcSVGLength(match(#"\bheight\s*=\s*["']([\d.]+)"#))
    let vbW = gcSVGLength(match(#"\bviewBox\s*=\s*["']\s*[\d.-]+\s+[\d.-]+\s+([\d.]+)"#))
    let vbH = gcSVGLength(match(#"\bviewBox\s*=\s*["']\s*[\d.-]+\s+[\d.-]+\s+[\d.]+\s+([\d.]+)"#))
    return (w != 0 ? w : vbW, h != 0 ? h : vbH)
}

func gcRegexReplace(_ s: String, _ pattern: String, _ template: String) -> (String, Bool) {
    guard let re = try? NSRegularExpression(pattern: pattern) else { return (s, false) }
    let range = NSRange(s.startIndex..., in: s)
    let matched = re.firstMatch(in: s, range: range) != nil
    let out = re.stringByReplacingMatches(in: s, range: range, withTemplate: template)
    return (out, matched)
}

/// Port of the web sanitizeSvg rules (helpers/svg.ts).
func gcSanitizeSVG(_ source: String) -> GCImageSVGReport {
    let raw = source.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.isEmpty { return GCImageSVGReport(valid: false, error: "The SVG is empty.", warnings: [], removed: [], width: 0, height: 0, elements: [:], sanitized: "") }
    if (try? NSRegularExpression(pattern: #"<svg[\s>]"#)) == nil || (try! NSRegularExpression(pattern: #"<svg[\s>]"#, options: .caseInsensitive)).firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) == nil {
        return GCImageSVGReport(valid: false, error: "The file has no <svg> root element.", warnings: [], removed: [], width: 0, height: 0, elements: [:], sanitized: "")
    }
    var removed: [String] = []
    var warnings: [String] = []
    var svg = raw
    var (s1, m1) = gcRegexReplace(svg, #"<!DOCTYPE[^>]*(\[[^\]]*\]\s*)?>"#, "")
    if m1 { removed.append("DOCTYPE declarations (entity expansion risk)"); svg = s1 }
    let blocked = ["script", "foreignObject", "iframe", "object", "embed", "link", "meta", "style", "animate", "set", "handler"]
    for tag in blocked {
        let (a, ma) = gcRegexReplace(svg, #"<\s*"# + tag + #"\b[^>]*>[\s\S]*?<\s*/\s*"# + tag + #"\s*>"#, "")
        if ma { removed.append("<\(tag)> elements and their content"); svg = a }
        let (b, mb) = gcRegexReplace(svg, #"<\s*/?\s*"# + tag + #"\b[^>]*>"#, "")
        if mb { removed.append("<\(tag)> elements"); svg = b }
        _ = s1; _ = m1
    }
    // Event handlers -> data-blocked-event=""
    if let re = try? NSRegularExpression(pattern: #"\bon[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)"#, options: [.caseInsensitive]) {
        let range = NSRange(svg.startIndex..., in: svg)
        if re.firstMatch(in: svg, range: range) != nil {
            removed.append("inline event handlers")
            svg = re.stringByReplacingMatches(in: svg, range: range, withTemplate: "data-blocked-event=\"\"")
        }
    }
    if let re = try? NSRegularExpression(pattern: #"\b(?:href|src|xlink:href|filter|fill|stroke|clip-path|mask)\s*=\s*["']\s*(?:javascript|data:text/html|vbscript):[^"']*["']?"#, options: .caseInsensitive) {
        let range = NSRange(svg.startIndex..., in: svg)
        if re.firstMatch(in: svg, range: range) != nil {
            removed.append("javascript: and data:text/html URLs")
            // blockedAttribute keeps the attribute name and '='
            svg = re.stringByReplacingMatches(in: svg, range: range, withTemplate: "")
        }
    }
    if let re = try? NSRegularExpression(pattern: #"\b(?:href|src|xlink:href)\s*=\s*["']\s*(?:https?:)?//[^"']*["']?"#, options: .caseInsensitive) {
        let range = NSRange(svg.startIndex..., in: svg)
        if re.firstMatch(in: svg, range: range) != nil {
            removed.append("external image/link URLs")
            svg = re.stringByReplacingMatches(in: svg, range: range, withTemplate: "")
        }
    }
    let (c1, mc1) = gcRegexReplace(svg, #"@import\s+[^;]+;?|url\s*\(\s*["']?\s*(?:https?:)?//[^)]*\)"#, "")
    if mc1 { removed.append("CSS @import and remote url() references"); svg = c1 }
    let size = gcSVGDimensions(svg)
    if size.0 == 0 || size.1 == 0 { warnings.append("No intrinsic width/height or usable viewBox; a 512px default is used for rasterisation.") }
    if !svg.contains("xmlns") {
        warnings.append("No xmlns attribute; one was added for rasterisation.")
        if let re = try? NSRegularExpression(pattern: #"<svg\b"#, options: .caseInsensitive) {
            svg = re.stringByReplacingMatches(in: svg, range: NSRange(svg.startIndex..., in: svg), withTemplate: "<svg xmlns=\"http://www.w3.org/2000/svg\"")
        }
    }
    var elements: [String: Int] = [:]
    if let re = try? NSRegularExpression(pattern: #"<\s*([a-zA-Z][\w:-]*)\b"#) {
        for m in re.matches(in: svg, range: NSRange(svg.startIndex..., in: svg)) {
            if let r = Range(m.range(at: 1), in: svg) {
                let tag = String(svg[r]).lowercased()
                elements[tag, default: 0] += 1
            }
        }
    }
    let opens = svg.lowercased().components(separatedBy: "<svg").count - 1
    let closes = (try? NSRegularExpression(pattern: #"</svg\s*>"#, options: .caseInsensitive).matches(in: svg, range: NSRange(svg.startIndex..., in: svg)).count) ?? 0
    if opens != closes {
        return GCImageSVGReport(valid: false, error: "Malformed SVG: <svg> tags are not balanced.", warnings: warnings, removed: removed, width: size.0, height: size.1, elements: elements, sanitized: svg)
    }
    return GCImageSVGReport(valid: true, error: nil, warnings: warnings, removed: removed, width: size.0, height: size.1, elements: elements, sanitized: svg)
}

func gcOptimizeSVG(_ source: String) -> (svg: String, removed: [String]) {
    let report = gcSanitizeSVG(source)
    var out = report.sanitized
    let subs: [(String, String)] = [
        (#"<!--[\s\S]*?-->"#, ""),
        (#"\sxmlns:(inkscape|sodipodi)="[^"]*""#, ""),
        (#"\s(inkscape|sodipodi):[\w-]+="[^"]*""#, ""),
        (#">\s+<"# , "><"),
        (#"\s{2,}"#, " "),
        (#"<metadata\b[^>]*>[\s\S]*?</metadata>"#, ""),
        (#"<title\b[^>]*>[\s\S]*?</title>"#, ""),
        (#"<desc\b[^>]*>[\s\S]*?</desc>"#, ""),
    ]
    for (p, t) in subs {
        if let re = try? NSRegularExpression(pattern: p, options: .caseInsensitive) {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: t)
        }
    }
    out = out.trimmingCharacters(in: .whitespacesAndNewlines)
    return (out, report.removed + ["comments", "editor metadata", "collapsed whitespace"])
}

func gcRasterizeSVG(_ sanitized: String, width: Int, height: Int, slug: String) throws -> CGImage {
    #if os(macOS)
    guard let image = NSImage(data: Data(sanitized.utf8)) else {
        throw gcInvalid(slug, "The SVG could not be rendered. It may contain unsupported features.")
    }
    // Masks/filters in SVG are not rasterized by NSImage reliably: fail honestly.
    let lower = sanitized.lowercased()
    if lower.contains("<mask") || lower.contains("<filter") {
        throw gcUnsupported(slug, "SVG masks/filters are not supported by the native SVG rasterizer (codec).")
    }
    let ctx = try gcDrawingContext(width: width, height: height, slug: slug, background: nil)
    // Draw via a bitmap rep scaled to the target.
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    guard let cg = rep.cgImage else { throw gcInvalid(slug, "The SVG could not be rendered. It may contain unsupported features.") }
    _ = ctx
    return cg
    #else
    throw gcUnsupported(slug, "SVG rasterization is not available on iOS in ImageIO (codec). Use the SVG optimizer or inspector.")
    #endif
}

func gcSVGSource(_ input: ToolInput, slug: String) throws -> String {
    var source = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if source.isEmpty, let f = input.files.first {
        source = String(data: f.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    guard !source.isEmpty else { throw gcInvalid(slug, "Paste SVG markup or upload an .svg file.") }
    return source
}

func gcSVGTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let mode: String = gcHas(input, "mode") ? gcOptString(input, "mode").lowercased()
        : (slug == "svg-to-png" ? "rasterize" : slug == "svg-optimizer" ? "optimize" : slug == "svg-inspector" ? "inspect" : "view")
    let source = try gcSVGSource(input, slug: slug)
    let report = gcSanitizeSVG(source)
    guard report.valid else { throw gcInvalid(slug, report.error ?? "Invalid SVG.") }
    if mode == "rasterize" {
        let formatRaw = gcOptString(input, "format", "png").lowercased()
        if formatRaw == "svg" { throw gcInvalid(slug, "SVG to PNG cannot output SVG. Choose PNG, JPEG or WebP.") }
        let format = GCImageFormat.parse(formatRaw, fallback: .png)
        try gcAssertEncodable(format, slug: slug)
        if format == .webp { throw gcUnsupported(slug, "WebP encoding is not available in ImageIO on this platform (codec). Choose PNG or JPEG.") }
        let width = gcClampInt(gcOptDouble(input, "width", Double(report.width != 0 ? report.width : 512)), 1, 16384)
        let height = gcClampInt(gcOptDouble(input, "height", Double(report.height != 0 ? report.height : width)), 1, 16384)
        try gcCheckPixelCap(width, height, slug: slug, name: "svg")
        let raster = try gcRasterizeSVG(report.sanitized, width: width, height: height, slug: slug)
        let data = try gcEncode(raster, format: format, quality: gcQuality(input, 1), slug: slug)
        await progress.report(100, "Done")
        return gcImageOutput(data: data, format: format, name: "image.\(format.ext)", width: width, height: height,
                             notice: report.removed.isEmpty ? nil : "Removed unsafe content before rasterising: \(report.removed.joined(separator: ", ")).",
                             metadata: ["width": .number(Double(width)), "height": .number(Double(height)), "format": .string(format.rawValue)])
    }
    if mode == "optimize" {
        let (optimized, removed) = gcOptimizeSVG(source)
        await progress.report(100, "Done")
        return ToolOutput(text: optimized,
                          preview: PreviewPayload(kind: .html, html: optimized),
                          files: [NamedBytes(name: "optimized.svg", data: Data(optimized.utf8), typeIdentifier: "public.svg-image")],
                          metadata: ["originalBytes": .number(Double(source.utf8.count)),
                                     "optimizedBytes": .number(Double(optimized.utf8.count)),
                                     "savedPercent": .number(source.utf8.isEmpty ? 0 : ((Double(source.utf8.count - optimized.utf8.count) / Double(max(1, source.utf8.count))) * 1000).rounded() / 10)],
                          notice: "Removed: \(removed.joined(separator: ", ")).")
    }
    if mode == "inspect" {
        let elementsStr = report.elements.keys.sorted().map { "\($0)(\(report.elements[$0]!))" }.joined(separator: ", ")
        let text = [
            "Valid: \(report.valid ? "yes" : "no — \(report.error ?? "unknown error")")",
            "Intrinsic size: \(report.width != 0 ? String(report.width) : "auto")×\(report.height != 0 ? String(report.height) : "auto")",
            "Bytes: \(source.utf8.count)",
            "Elements: \(elementsStr.isEmpty ? "none" : elementsStr)",
            "Removed for safety: \(report.removed.isEmpty ? "none" : report.removed.joined(separator: ", "))",
            "Warnings: \(report.warnings.isEmpty ? "none" : report.warnings.joined(separator: "; "))",
        ].joined(separator: "\n")
        await progress.report(100, "Done")
        return ToolOutput(text: text, preview: PreviewPayload.text(text),
                          metadata: ["width": .number(Double(report.width)), "height": .number(Double(report.height)),
                                     "bytes": .number(Double(source.utf8.count))])
    }
    // view mode: return sanitized SVG file + html preview
    await progress.report(100, "Done")
    return ToolOutput(text: report.sanitized,
                      preview: PreviewPayload(kind: .html, html: report.sanitized),
                      files: [NamedBytes(name: "image.svg", data: Data(report.sanitized.utf8), typeIdentifier: "public.svg-image")],
                      metadata: ["width": .number(Double(report.width)), "height": .number(Double(report.height))],
                      notice: report.removed.isEmpty ? nil : "Removed unsafe content: \(report.removed.joined(separator: ", ")).")
}
