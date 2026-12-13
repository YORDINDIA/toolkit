import Foundation
import ImageIO
import CoreGraphics
import CoreText

public struct GCImageEngine: ToolEngine {
    public let slug: String
    public init(slug: String) { self.slug = slug }
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await gcRun(slug: slug, input: input, progress: progress)
    }
}

func gcRun(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    switch slug {
    // Convert family
    case "image-convert", "jpg-to-png", "png-to-jpg", "jpg-to-webp", "png-to-webp",
         "webp-to-jpg", "webp-to-png", "avif-to-jpg", "avif-to-png", "bmp-to-png", "gif-to-png",
         "batch-convert":
        return try await gcConvert(slug: slug, input: input, progress: progress)
    case "image-compress", "batch-compress":
        return try await gcCompress(slug: slug, input: input, progress: progress)
    case "image-resize", "batch-resize":
        return try await gcResizeTool(slug: slug, input: input, progress: progress)
    case "image-crop", "batch-crop":
        return try await gcCropTool(slug: slug, input: input, progress: progress)
    case "image-rotate", "image-flip", "batch-rotate", "image-transform":
        return try await gcRotateTool(slug: slug, input: input, progress: progress)
    case "image-border", "rounded-corners", "circle-crop":
        return try await gcBorderTool(slug: slug, input: input, progress: progress)
    case "image-combine", "screenshot-stitch-horizontal", "screenshot-stitch-vertical":
        return try await gcCombineTool(slug: slug, input: input, progress: progress)
    case "image-compare":
        return try await gcCompareTool(slug: slug, input: input, progress: progress)
    case "image-palette", "color-extractor":
        return try await gcPaletteTool(slug: slug, input: input, progress: progress)
    case "image-dimensions":
        return try await gcDimensionsTool(slug: slug, input: input, progress: progress)
    case "image-metadata":
        return try await gcMetadataTool(slug: slug, input: input, progress: progress)
    case "remove-metadata":
        return try await gcRemoveMetadataTool(slug: slug, input: input, progress: progress)
    case "image-to-ascii":
        return try await gcAsciiTool(slug: slug, input: input, progress: progress)
    case "image-to-base64":
        return try await gcBase64Tool(slug: slug, input: input, progress: progress)
    case "image-viewer":
        return try await gcViewerTool(slug: slug, input: input, progress: progress)
    case "image-watermark":
        return try await gcWatermarkTool(slug: slug, input: input, progress: progress)
    case "image-split":
        return try await gcSplitTool(slug: slug, input: input, progress: progress)
    case "remove-background", "remove-white-background", "green-screen-remover", "signature-extractor":
        return try await gcRemoveBackgroundTool(slug: slug, input: input, progress: progress)
    // Batch / composition family (GCImageBatch.swift)
    case "batch-images":
        return try await gcBatchImages(slug: slug, input: input, progress: progress)
    case "contact-sheet":
        return try await gcContactSheet(slug: slug, input: input, progress: progress)
    case "sprite-sheet-generator":
        return try await gcSpriteSheet(slug: slug, input: input, progress: progress)
    case "favicon-generator", "image-to-ico", "app-icon-generator":
        return try await gcFaviconTool(slug: slug, input: input, progress: progress)
    case "gif-frames":
        return try await gcGifFrames(slug: slug, input: input, progress: progress)
    // SVG family
    case "svg-tools", "svg-optimizer", "svg-inspector", "svg-to-png":
        return try await gcSVGTool(slug: slug, input: input, progress: progress)
    default:
        throw gcUnsupported(slug, "This tool is not available in the native app yet.")
    }
}

// MARK: - Convert

func gcConvertTarget(slug: String, input: ToolInput) -> GCImageFormat {
    if gcHas(input, "to") { return GCImageFormat.parse(input.options.string("to"), fallback: .png) }
    if gcHas(input, "format") { return GCImageFormat.parse(input.options.string("format"), fallback: .png) }
    switch slug {
    case "jpg-to-png", "webp-to-png", "avif-to-png", "bmp-to-png", "gif-to-png": return .png
    case "png-to-jpg", "webp-to-jpg", "avif-to-jpg": return .jpeg
    case "jpg-to-webp", "png-to-webp": return .webp
    default: return .png
    }
}

func gcConvert(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let batch = slug == "batch-convert" || input.options.bool("batch", default: false)
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: batch ? 500 : 1)
    let target = gcConvertTarget(slug: slug, input: input)
    try gcAssertEncodable(target, slug: slug)
    let quality = gcQuality(input, 0.85)
    let bg = gcColorOpt(input, "background", "#ffffff")
    let declared = gcOptString(input, "from").lowercased()
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    var mismatches: [String] = []
    var sourceFormat: MetadataValue = .string(declared.isEmpty ? "auto" : declared)
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug)
        if i == 0, let f = decoded.format { sourceFormat = .string(f.rawValue) }
        if !declared.isEmpty {
            let byType = file.typeIdentifier?.lowercased().contains(declared.replacingOccurrences(of: "jpg", with: "jpeg")) ?? false
            let byName = file.name.lowercased().hasSuffix(".\(declared)")
            if !byType && !byName { mismatches.append(file.name) }
        }
        let data = try gcEncode(decoded.image, format: target, quality: quality, background: bg, slug: slug)
        outputs.append(("\(gcBaseName(file.name)).\(target.ext)", data, target))
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Converted \(i + 1)/\(files.count)")
    }
    let notice = mismatches.isEmpty ? nil : "Source format differed from the selected \"from\" format for: \(mismatches.joined(separator: ", "))."
    if batch || outputs.count > 1 {
        let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
        return ToolOutput(files: [NamedBytes(name: "converted-\(target.ext).zip", data: zip, typeIdentifier: "public.zip")],
                          metadata: ["from": sourceFormat, "to": .string(target.rawValue), "files": .number(Double(outputs.count))],
                          notice: notice)
    }
    let first = outputs[0]
    let decoded = try gcDecodeData(first.data, slug: slug, name: first.name)
    return gcImageOutput(data: first.data, format: target, name: first.name, width: decoded.width, height: decoded.height,
                         notice: notice,
                         metadata: ["from": sourceFormat, "to": .string(target.rawValue), "files": .number(1)])
}

// MARK: - Compress

func gcCompress(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let batch = slug == "batch-compress" || input.options.bool("batch", default: false)
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: batch ? 500 : 1)
    let quality = gcQuality(input, 0.8)
    var explicit: GCImageFormat?
    var sameAsSource = false
    if gcHas(input, "format") || gcHas(input, "to") {
        let raw = gcOptString(input, gcHas(input, "format") ? "format" : "to").lowercased()
        if raw == "same" || raw.isEmpty { sameAsSource = true }
        else { explicit = GCImageFormat.parse(raw, fallback: .jpeg) }
    } else {
        explicit = .jpeg
    }
    if let e = explicit { try gcAssertEncodable(e, slug: slug) }
    let maxDim = gcOptDouble(input, "maxDimension", 0)
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    var notice: String?
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug)
        var format = explicit ?? decoded.format ?? .jpeg
        if sameAsSource {
            format = decoded.format ?? .jpeg
            if format == .webp || format == .gif || format == .bmp || format == .ico {
                // No silent mislabeling: bytes, name and notice all say JPEG.
                format = .jpeg
                notice = "Source \(decoded.format?.rawValue.uppercased() ?? "") cannot be encoded by ImageIO; JPEG was used instead."
            }
        }
        var image = decoded.image
        if maxDim > 0 {
            let longest = max(image.width, image.height)
            if Double(longest) > maxDim {
                let s = maxDim / Double(longest)
                let nw = max(1, Int((Double(image.width) * s).rounded()))
                let nh = max(1, Int((Double(image.height) * s).rounded()))
                image = try gcResize(image, targetW: nw, targetH: nh, mode: "stretch",
                                     background: gcColorOpt(input, "background", "#ffffff"), slug: slug)
            }
        }
        let data = try gcEncode(image, format: format, quality: quality, background: gcColorOpt(input, "background", "#ffffff"), slug: slug)
        if data.count >= file.data.count {
            // Never hand back a larger file (web parity).
            let fmt = decoded.format ?? format
            outputs.append((file.name.isEmpty ? "image.\(fmt.ext)" : file.name, file.data, fmt))
            if i == 0 { notice = notice ?? "Original is already smaller. The original file is returned unchanged." }
        } else {
            outputs.append(("\(gcBaseName(file.name))-compressed.\(format.ext)", data, format))
        }
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Compressed \(i + 1)/\(files.count)")
    }
    if outputs.count > 1 {
        let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
        return ToolOutput(files: [NamedBytes(name: "compressed-images.zip", data: zip, typeIdentifier: "public.zip")], notice: notice)
    }
    let first = outputs[0]
    let ratio = Double(first.data.count) / Double(max(1, files[0].data.count)) * 100
    let firstDecoded = try gcDecodeData(first.data, slug: slug, name: first.name)
    return gcImageOutput(data: first.data, format: first.format, name: first.name, width: firstDecoded.width, height: firstDecoded.height, notice: notice,
                         metadata: ["originalBytes": .number(Double(files[0].data.count)),
                                    "compressedBytes": .number(Double(first.data.count)),
                                    "percentOfOriginal": .number(ratio.rounded()),
                                    "quality": .number(quality),
                                    "format": .string(first.format.rawValue)])
}

// MARK: - Resize

func gcResizeTargetSize(w: Int, h: Int, input: ToolInput, slug: String) throws -> (Int, Int) {
    if gcHas(input, "percent") {
        let p = gcOptDouble(input, "percent", 0)
        if p > 0 { return (max(1, Int((Double(w) * p / 100).rounded())), max(1, Int((Double(h) * p / 100).rounded()))) }
    }
    let hasW = gcHas(input, "width") && gcOptDouble(input, "width", 0) > 0
    let hasH = gcHas(input, "height") && gcOptDouble(input, "height", 0) > 0
    let lock = gcHas(input, "lockAspect") ? input.options.bool("lockAspect", default: true) : true
    if hasW && hasH {
        let rw = gcOptDouble(input, "width", 0), rh = gcOptDouble(input, "height", 0)
        if !lock { return (Int(rw.rounded()), Int(rh.rounded())) }
        let s = min(rw / Double(w), rh / Double(h))
        return (max(1, Int((Double(w) * s).rounded())), max(1, Int((Double(h) * s).rounded())))
    }
    if hasW {
        let rw = gcOptDouble(input, "width", 0)
        return (Int(rw.rounded()), lock ? max(1, Int((Double(h) * rw / Double(w)).rounded())) : h)
    }
    if hasH {
        let rh = gcOptDouble(input, "height", 0)
        return (lock ? max(1, Int((Double(w) * rh / Double(h)).rounded())) : w, Int(rh.rounded()))
    }
    if gcHas(input, "maxSide") {
        let m = gcOptDouble(input, "maxSide", 0)
        if m > 0 {
            let s = min(1, m / Double(max(w, h)))
            return (max(1, Int((Double(w) * s).rounded())), max(1, Int((Double(h) * s).rounded())))
        }
    }
    throw gcInvalid(slug, "Enter a width, a height, a percentage or a maximum side length.")
}

func gcResizeTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let batch = slug == "batch-resize" || input.options.bool("batch", default: false)
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: batch ? 500 : 1)
    let format = gcFormatOpt(input, .png)
    try gcAssertEncodable(format, slug: slug)
    let quality = gcQuality(input, 0.95)
    let bg = gcColorOpt(input, "background", "#ffffff")
    var mode = gcOptString(input, "mode").lowercased()
    if mode.isEmpty { mode = "cover" }
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    var sizes: [String] = []
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug)
        let (tw, th) = try gcResizeTargetSize(w: decoded.width, h: decoded.height, input: input, slug: slug)
        if tw > 16384 || th > 16384 { throw gcInvalid(slug, "Target size \(tw)×\(th) exceeds the 16384px canvas limit.") }
        try gcCheckPixelCap(tw, th, slug: slug, name: file.name)
        var effMode = mode
        // With lock off and both sides given, the requested box is exact (stretch).
        let lock = gcHas(input, "lockAspect") ? input.options.bool("lockAspect", default: true) : true
        if !gcHas(input, "mode") && !lock && gcHas(input, "width") && gcHas(input, "height") { effMode = "stretch" }
        let resized = try gcResize(decoded.image, targetW: tw, targetH: th, mode: effMode, background: bg, slug: slug)
        let data = try gcEncode(resized, format: format, quality: quality, background: bg, slug: slug)
        outputs.append(("\(gcBaseName(file.name))-resized.\(format.ext)", data, format))
        sizes.append("\(tw)×\(th)")
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Resized \(i + 1)/\(files.count)")
    }
    if outputs.count > 1 {
        let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
        return ToolOutput(files: [NamedBytes(name: "resized-images.zip", data: zip, typeIdentifier: "public.zip")],
                          metadata: ["sizes": .string(sizes.joined(separator: ", "))])
    }
    let first = outputs[0]
    let dims = first.name // sizes string carries exact dims
    _ = dims
    let sizeParts = sizes[0].split(separator: "×")
    return gcImageOutput(data: first.data, format: format, name: first.name,
                         width: Int(sizeParts.first ?? "0") ?? 0, height: Int(sizeParts.last ?? "0") ?? 0,
                         metadata: ["width": .number(Double(Int(sizeParts.first ?? "0") ?? 0)),
                                    "height": .number(Double(Int(sizeParts.last ?? "0") ?? 0))])
}

// MARK: - Crop

func gcParseAspect(_ raw: String) -> Double? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    if s.isEmpty || s == "free" || s == "original" { return nil }
    if let v = Double(s), v > 0 { return v }
    let parts = s.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    guard parts.count == 2, parts[1] > 0 else { return nil }
    let r = parts[0] / parts[1]
    return r > 0 ? r : nil
}

func gcFitRect(w: Int, h: Int, aspect: Double?) -> (x: Int, y: Int, w: Int, h: Int) {
    guard let a = aspect else { return (0, 0, w, h) }
    var cw = Double(w), ch = cw / a
    if ch > Double(h) { ch = Double(h); cw = ch * a }
    return (Int(((Double(w) - cw) / 2).rounded()), Int(((Double(h) - ch) / 2).rounded()), max(1, Int(cw.rounded())), max(1, Int(ch.rounded())))
}

func gcCropTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let batch = slug == "batch-crop" || input.options.bool("batch", default: false)
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: batch ? 500 : 1)
    let format = gcFormatOpt(input, .png)
    try gcAssertEncodable(format, slug: slug)
    func normalise(_ v: Double, _ size: Int) -> Int { (v > 0 && v <= 1) ? Int((v * Double(size)).rounded()) : Int(v.rounded()) }
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug)
        let fit = gcFitRect(w: decoded.width, h: decoded.height, aspect: gcParseAspect(gcOptString(input, "aspect", "free")))
        var rw = fit.w, rh = fit.h
        if gcHas(input, "width") { rw = normalise(gcOptDouble(input, "width", 0), decoded.width) }
        if gcHas(input, "height") { rh = normalise(gcOptDouble(input, "height", 0), decoded.height) }
        var rx = fit.x, ry = fit.y
        if gcHas(input, "x") { rx = normalise(gcOptDouble(input, "x", 0), decoded.width) }
        if gcHas(input, "y") { ry = normalise(gcOptDouble(input, "y", 0), decoded.height) }
        rx = min(max(0, rx), decoded.width - 1); ry = min(max(0, ry), decoded.height - 1)
        rw = max(1, min(decoded.width - rx, rw)); rh = max(1, min(decoded.height - ry, rh))
        let cropped = try gcCropPixels(image: decoded.image, x: rx, y: ry, w: rw, h: rh, slug: slug)
        let data = try gcEncode(cropped, format: format, quality: gcQuality(input, 0.95), slug: slug)
        outputs.append(("\(gcBaseName(file.name))-cropped.\(format.ext)", data, format))
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Cropped \(i + 1)/\(files.count)")
    }
    if outputs.count > 1 {
        let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
        return ToolOutput(files: [NamedBytes(name: "cropped-images.zip", data: zip, typeIdentifier: "public.zip")])
    }
    let first = outputs[0]
    let dec = try gcDecodeData(first.data, slug: slug, name: first.name)
    return gcImageOutput(data: first.data, format: format, name: first.name, width: dec.width, height: dec.height)
}

// MARK: - Rotate / flip

func gcRotateTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let mode: String = {
        if gcHas(input, "mode") { return gcOptString(input, "mode").lowercased() }
        switch slug {
        case "image-flip": return "flip"
        case "batch-rotate": return "batch-rotate"
        case "image-transform": return "transform"
        default: return "rotate"
        }
    }()
    let batch = slug == "batch-rotate" || slug == "image-transform" || input.options.bool("batch", default: false)
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: batch ? 500 : 1)
    let format = gcFormatOpt(input, .png)
    try gcAssertEncodable(format, slug: slug)
    let degrees: Double = {
        if mode == "flip" { return 0 }
        if gcHas(input, "degrees") { return gcOptDouble(input, "degrees", 0) }
        if gcHas(input, "angle") { return gcOptDouble(input, "angle", 0) }
        return mode == "transform" ? 0 : 90
    }()
    let flipRaw = gcOptString(input, "flip", "none").lowercased()
    let effectiveFlip = (mode == "flip" && flipRaw == "none") ? "horizontal" : flipRaw
    let flipH = input.options.bool("flipH", default: false) || input.options.bool("horizontal", default: false) || effectiveFlip == "horizontal"
    let flipV = input.options.bool("flipV", default: false) || input.options.bool("vertical", default: false) || effectiveFlip == "vertical"
    let bg = gcColorOpt(input, "background", "#ffffff")
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug) // decode applies EXIF orientation
        let transformed = try gcTransform(decoded.image, degrees: degrees, flipH: flipH, flipV: flipV, background: bg, slug: slug)
        let data = try gcEncode(transformed, format: format, quality: gcQuality(input, 0.95), background: bg, slug: slug)
        outputs.append(("\(gcBaseName(file.name))-rotated.\(format.ext)", data, format))
        await progress.report(Double(20 + (i + 1) * 75 / files.count), "Transformed \(i + 1)/\(files.count)")
    }
    if outputs.count > 1 {
        let zip = try gcBuildZip(outputs.map { ($0.name, $0.data) }, slug: slug)
        return ToolOutput(files: [NamedBytes(name: "transformed-images.zip", data: zip, typeIdentifier: "public.zip")])
    }
    let first = outputs[0]
    let dec = try gcDecodeData(first.data, slug: slug, name: first.name)
    return gcImageOutput(data: first.data, format: format, name: first.name, width: dec.width, height: dec.height,
                         metadata: ["mode": .string(mode), "degrees": .number(degrees),
                                    "flipH": .bool(flipH), "flipV": .bool(flipV)])
}

// MARK: - Border / rounded / circle

func gcBorderTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    try gcCheckCancelled(progress)
    let decoded = try gcDecode(file, slug: slug)
    let src = decoded.image
    let shape: String = gcHas(input, "shape") ? gcOptString(input, "shape").lowercased()
        : (slug == "circle-crop" ? "circle" : slug == "rounded-corners" ? "rounded" : "border")
    var result: CGImage
    if shape == "circle" {
        let size = min(src.width, src.height)
        let x = (src.width - size) / 2, y = (src.height - size) / 2
        let cropped = try gcCropPixels(image: src, x: x, y: y, w: size, h: size, slug: slug)
        let ctx = try gcDrawingContext(width: size, height: size, slug: slug, background: nil)
        ctx.beginPath()
        ctx.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: CGFloat(size) / 2, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.clip()
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))
        result = try gcFinish(ctx, slug: slug)
    } else if shape == "rounded" {
        var radius = gcOptDouble(input, "radius", Double(min(src.width, src.height)) * 0.12)
        if radius > 0 && radius <= 1 { radius *= Double(min(src.width, src.height)) }
        let ctx = try gcDrawingContext(width: src.width, height: src.height, slug: slug, background: nil)
        gcRoundedRectPath(ctx, x: 0, y: 0, w: CGFloat(src.width), h: CGFloat(src.height), r: CGFloat(radius))
        ctx.clip()
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
        result = try gcFinish(ctx, slug: slug)
    } else {
        let padding = gcClampInt(gcOptDouble(input, "padding", 24), 0, 400)
        let border = gcClampInt(gcOptDouble(input, "border", 8), 0, 200)
        let shadow = gcClampInt(gcOptDouble(input, "shadowBlur", 24), 0, 200)
        let ox = gcClampInt(gcOptDouble(input, "shadowX", 0), -200, 200)
        let oy = gcClampInt(gcOptDouble(input, "shadowY", 12), -200, 200)
        let radiusOpt = gcOptDouble(input, "radius", 0)
        let outer = padding + border + shadow + abs(ox)
        let outW = src.width + outer * 2
        let outH = src.height + outer * 2 + abs(oy)
        let bg = gcColorOpt(input, "background", "#f3f0e8")
        let borderColor = gcColorOpt(input, "borderColor", "#1b2430")
        let ctx = try gcDrawingContext(width: outW, height: outH, slug: slug, background: bg)
        // CGContext y is bottom-up: cloud coords below are from bottom.
        let rectW = src.width + (padding + border) * 2
        let rectH = src.height + (padding + border) * 2
        let rectX = CGFloat(outer)
        // visual top = outer + max(0,oy); bottom = outH - top - rectH
        let topY = outer + max(0, oy)
        let rectBottom = CGFloat(outH - topY - rectH)
        if shadow > 0 {
            ctx.saveGState()
            let shColor = gcParseColor(gcOptString(input, "shadowColor", "rgba(20,24,32,0.28)"), fallback: GCImageRGB(r: 20, g: 24, b: 32))
            ctx.setShadow(offset: CGSize(width: CGFloat(ox), height: CGFloat(-oy)), blur: CGFloat(shadow), color: shColor.cgColor)
            gcRoundedRectPath(ctx, x: rectX, y: rectBottom, w: CGFloat(rectW), h: CGFloat(rectH), r: CGFloat(radiusOpt))
            ctx.setFillColor(borderColor.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        gcRoundedRectPath(ctx, x: rectX, y: rectBottom, w: CGFloat(rectW), h: CGFloat(rectH), r: CGFloat(radiusOpt))
        ctx.setFillColor(borderColor.cgColor)
        ctx.fillPath()
        // Inner image area: inset by border, image drawn inside padding.
        let innerX = rectX + CGFloat(border + padding)
        let innerBottom = rectBottom + CGFloat(border + padding)
        ctx.saveGState()
        gcRoundedRectPath(ctx, x: rectX + CGFloat(border), y: rectBottom + CGFloat(border),
                           w: CGFloat(rectW - border * 2), h: CGFloat(rectH - border * 2), r: Swift.max(0 as CGFloat, CGFloat(radiusOpt) - CGFloat(border)))
        ctx.clip()
        ctx.draw(src, in: CGRect(x: innerX, y: innerBottom, width: CGFloat(src.width), height: CGFloat(src.height)))
        ctx.restoreGState()
        result = try gcFinish(ctx, slug: slug)
    }
    let format = gcFormatOpt(input, .png)
    let data = try gcEncode(result, format: format, quality: gcQuality(input, 0.95), slug: slug)
    await progress.report(100, "Done")
    return gcImageOutput(data: data, format: format, name: "\(gcBaseName(file.name))-edited.\(format.ext)",
                         width: result.width, height: result.height,
                         metadata: ["shape": .string(shape)])
}

// MARK: - Combine / stitch

func gcCombineGrid(images: [CGImage], columns: Int, gap: Int, padding: Int, background: GCImageRGB,
                   captions: [String]?, fontSize: Int, textColor: GCImageRGB, maxCell: Int, slug: String) throws -> CGImage {
    let captionH = (captions?.isEmpty == false) ? fontSize + 10 : 0
    let cells: [(w: Int, h: Int)] = images.map { img in
        let ratio = maxCell > 0 ? min(1, Double(maxCell) / Double(max(img.width, img.height))) : 1
        return (max(1, Int((Double(img.width) * ratio).rounded())), max(1, Int((Double(img.height) * ratio).rounded())))
    }
    let cols = max(1, columns)
    let rows = (images.count + cols - 1) / cols
    var colW = [Int](repeating: 0, count: cols)
    var rowH = [Int](repeating: 0, count: rows)
    for (i, c) in cells.enumerated() {
        colW[i % cols] = max(colW[i % cols], c.w)
        rowH[i / cols] = max(rowH[i / cols], c.h + captionH)
    }
    let width = colW.reduce(0, +) + gap * max(0, cols - 1) + padding * 2
    let height = rowH.reduce(0, +) + gap * max(0, rows - 1) + padding * 2
    let ctx = try gcDrawingContext(width: width, height: height, slug: slug, background: background)
    ctx.interpolationQuality = .high
    for (i, img) in images.enumerated() {
        let col = i % cols, row = i / cols
        var x = padding, yTop = padding
        for c in 0..<col { x += colW[c] + gap }
        for r in 0..<row { yTop += rowH[r] + gap }
        let bottomY = height - yTop - cells[i].h
        ctx.draw(img, in: CGRect(x: x, y: bottomY, width: cells[i].w, height: cells[i].h))
        if let captions, i < captions.count, !captions[i].isEmpty {
            gcDrawTextLine(ctx, text: captions[i], x: CGFloat(x), topY: CGFloat(yTop + cells[i].h + 4),
                           canvasH: CGFloat(height), fontSize: CGFloat(fontSize), color: textColor)
        }
    }
    return try gcFinish(ctx, slug: slug)
}

func gcStitch(images: [CGImage], direction: String, overlap: Double, background: GCImageRGB, slug: String) throws -> CGImage {
    let off = min(0.9, max(0, overlap))
    if direction == "vertical" {
        let width = images.map(\.width).max() ?? 1
        var height = 0
        for (i, img) in images.enumerated() { height += i == 0 ? img.height : Int((Double(img.height) * (1 - off)).rounded()) }
        let ctx = try gcDrawingContext(width: width, height: height, slug: slug, background: background)
        var yTop = 0
        for (i, img) in images.enumerated() {
            let x = (width - img.width) / 2
            ctx.draw(img, in: CGRect(x: x, y: height - yTop - img.height, width: img.width, height: img.height))
            yTop += i == 0 ? img.height : Int((Double(img.height) * (1 - off)).rounded())
        }
        return try gcFinish(ctx, slug: slug)
    }
    let height = images.map(\.height).max() ?? 1
    var width = 0
    for (i, img) in images.enumerated() { width += i == 0 ? img.width : Int((Double(img.width) * (1 - off)).rounded()) }
    let ctx = try gcDrawingContext(width: width, height: height, slug: slug, background: background)
    var x = 0
    for (i, img) in images.enumerated() {
        let y = (height - img.height) / 2
        ctx.draw(img, in: CGRect(x: x, y: y, width: img.width, height: img.height))
        x += i == 0 ? img.width : Int((Double(img.width) * (1 - off)).rounded())
    }
    return try gcFinish(ctx, slug: slug)
}

func gcCombineTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 2, max: 500)
    var images: [CGImage] = []
    for (i, f) in files.enumerated() {
        try gcCheckCancelled(progress)
        images.append(try gcDecode(f, slug: slug).image)
        await progress.report(Double((i + 1) * 20 / files.count), "Loaded \(i + 1)/\(files.count)")
    }
    let axisSlug = slug == "screenshot-stitch-vertical" ? "vertical" : slug == "screenshot-stitch-horizontal" ? "horizontal" : ""
    let axis = gcHas(input, "axis") ? gcOptString(input, "axis").lowercased() : axisSlug
    let format = gcFormatOpt(input, .png)
    try gcAssertEncodable(format, slug: slug)
    let combined: CGImage
    let axisLabel: String
    if axis == "vertical" || axis == "horizontal" {
        combined = try gcStitch(images: images, direction: axis, overlap: gcOptDouble(input, "overlap", 0),
                                background: gcColorOpt(input, "background", "#ffffff"), slug: slug)
        axisLabel = axis
    } else {
        let layout = gcOptString(input, "layout", "grid").lowercased()
        let captions = input.options.list("captions")
        if layout == "horizontal" {
            combined = try gcCombineGrid(images: images, columns: images.count, gap: gcClampInt(gcOptDouble(input, "gap", 12), 0, 200),
                                         padding: gcClampInt(gcOptDouble(input, "padding", 12), 0, 200),
                                         background: gcColorOpt(input, "background", "#f7f4ed"),
                                         captions: captions.isEmpty ? nil : captions,
                                         fontSize: gcClampInt(gcOptDouble(input, "fontSize", 18), 6, 200),
                                         textColor: gcColorOpt(input, "textColor", "#202733"),
                                         maxCell: gcClampInt(gcOptDouble(input, "maxCell", 0), 0, 8000), slug: slug)
        } else if layout == "vertical" {
            combined = try gcCombineGrid(images: images, columns: 1, gap: gcClampInt(gcOptDouble(input, "gap", 12), 0, 200),
                                         padding: gcClampInt(gcOptDouble(input, "padding", 12), 0, 200),
                                         background: gcColorOpt(input, "background", "#f7f4ed"),
                                         captions: captions.isEmpty ? nil : captions,
                                         fontSize: gcClampInt(gcOptDouble(input, "fontSize", 18), 6, 200),
                                         textColor: gcColorOpt(input, "textColor", "#202733"),
                                         maxCell: gcClampInt(gcOptDouble(input, "maxCell", 0), 0, 8000), slug: slug)
        } else {
            let cols = gcClampInt(gcOptDouble(input, "columns", 3), 1, 20)
            combined = try gcCombineGrid(images: images, columns: cols, gap: gcClampInt(gcOptDouble(input, "gap", 12), 0, 200),
                                         padding: gcClampInt(gcOptDouble(input, "padding", 12), 0, 200),
                                         background: gcColorOpt(input, "background", "#f7f4ed"),
                                         captions: captions.isEmpty ? nil : captions,
                                         fontSize: gcClampInt(gcOptDouble(input, "fontSize", 18), 6, 200),
                                         textColor: gcColorOpt(input, "textColor", "#202733"),
                                         maxCell: gcClampInt(gcOptDouble(input, "maxCell", 0), 0, 8000), slug: slug)
        }
        axisLabel = axis.isEmpty ? "grid" : axis
    }
    let data = try gcEncode(combined, format: format, quality: gcQuality(input, 0.95), slug: slug)
    await progress.report(100, "Done")
    return gcImageOutput(data: data, format: format, name: "combined-image.\(format.ext)", width: combined.width, height: combined.height,
                         metadata: ["images": .number(Double(images.count)), "axis": .string(axisLabel),
                                    "width": .number(Double(combined.width)), "height": .number(Double(combined.height))])
}

// MARK: - Compare

func gcCompareTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 2, max: 2)
    let a = try gcDecode(files[0], slug: slug)
    let b = try gcDecode(files[1], slug: slug)
    let mode = gcOptString(input, "mode", "difference").lowercased()
    let width = max(a.width, b.width), height = max(a.height, b.height)
    let result: CGImage
    if mode == "slider" || mode == "side" || mode == "side-by-side" {
        let ctx = try gcDrawingContext(width: width * 2, height: height, slug: slug, background: GCImageRGB(r: 255, g: 255, b: 255))
        ctx.draw(a.image, in: CGRect(x: 0, y: 0, width: a.width, height: a.height))
        ctx.draw(b.image, in: CGRect(x: width, y: 0, width: b.width, height: b.height))
        ctx.setFillColor(GCImageRGB(r: 17, g: 24, b: 39).cgColor)
        ctx.fill(CGRect(x: width - 2, y: 0, width: 4, height: height))
        result = try gcFinish(ctx, slug: slug)
    } else {
        let gain = min(10, max(1, gcOptDouble(input, "gain", 3)))
        let pa = try gcPixels(of: a.image, slug: slug)
        let pb = try gcPixels(of: b.image, slug: slug)
        var out = [UInt8](repeating: 255, count: width * height * 4)
        var totalDiff = 0.0
        for y in 0..<height {
            if y % 128 == 0 { try gcCheckCancelled(progress) }
            for x in 0..<width {
                let ai = (min(y, pa.h - 1) * pa.w + min(x, pa.w - 1)) * 4
                let bi = (min(y, pb.h - 1) * pb.w + min(x, pb.w - 1)) * 4
                let diff = (abs(Int(pa.bytes[ai]) - Int(pb.bytes[bi])) + abs(Int(pa.bytes[ai + 1]) - Int(pb.bytes[bi + 1])) + abs(Int(pa.bytes[ai + 2]) - Int(pb.bytes[bi + 2]))) / 3
                totalDiff += Double(diff)
                let v = UInt8(min(255, Int(Double(diff) * gain)))
                let d = (y * width + x) * 4
                out[d] = v; out[d + 1] = v; out[d + 2] = v; out[d + 3] = 255
            }
        }
        result = try gcImageFromPixels(w: width, h: height, bytes: out, slug: slug)
        let mean = totalDiff / Double(width * height)
        let data = try gcEncode(result, format: .png, slug: slug)
        await progress.report(100, "Done")
        return gcImageOutput(data: data, format: .png, name: "image-compare.png", width: width, height: height,
                             metadata: ["mode": .string(mode), "width": .number(Double(width)), "height": .number(Double(height)),
                                        "meanDifference": .number((mean * 1000).rounded() / 1000),
                                        "identical": .bool(mean == 0)])
    }
    let data = try gcEncode(result, format: .png, slug: slug)
    return gcImageOutput(data: data, format: .png, name: "image-compare.png", width: result.width, height: result.height,
                         metadata: ["mode": .string(mode), "width": .number(Double(result.width)), "height": .number(Double(result.height))])
}

// MARK: - Palette

func gcPaletteTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let count = gcClampInt(gcOptDouble(input, "count", 5), 1, 16)
    let (w, h, px) = try gcPixels(of: decoded.image, slug: slug)
    let step = max(1, Int((Double(w * h) / 60000).squareRoot().rounded(.down)))
    struct Bin { var r = 0; var g = 0; var b = 0; var n = 0 }
    var bins: [Int: Bin] = [:]
    var sampled = 0
    var y = 0
    while y < h {
        if y % 127 == 0 { try gcCheckCancelled(progress) }
        var x = 0
        while x < w {
            let p = (y * w + x) * 4
            if px[p + 3] >= 128 {
                let r = Int(px[p]), g = Int(px[p + 1]), b = Int(px[p + 2])
                let key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4)
                var bin = bins[key] ?? Bin()
                bin.r += r; bin.g += g; bin.b += b; bin.n += 1
                bins[key] = bin; sampled += 1
            }
            x += step
        }
        y += step
    }
    guard sampled > 0 else { throw gcInvalid(slug, "No visible pixels found in the image.") }
    var candidates = bins.values.map { bin -> (c: GCImageRGB, n: Int) in
        (GCImageRGB(r: UInt8(bin.r / bin.n), g: UInt8(bin.g / bin.n), b: UInt8(bin.b / bin.n)), bin.n)
    }.sorted { $0.n > $1.n }
    var selected: [(c: GCImageRGB, n: Int)] = []
    for cand in candidates {
        if selected.count >= count { break }
        let tooClose = selected.contains { o in
            let dr = Double(Int(o.c.r) - Int(cand.c.r)), dg = Double(Int(o.c.g) - Int(cand.c.g)), db = Double(Int(o.c.b) - Int(cand.c.b))
            return (dr * dr + dg * dg + db * db).squareRoot() < 48
        }
        if !tooClose { selected.append(cand) }
    }
    for cand in candidates {
        if selected.count >= count { break }
        if !selected.contains(where: { $0.c.hex == cand.c.hex }) { selected.append(cand) }
    }
    candidates = selected
    let describe = candidates.map { e -> String in
        let hsl = gcRGBToHSL(e.c)
        let pct = (Double(e.n) / Double(sampled) * 1000).rounded() / 10
        return "\(e.c.hex) — hue \(Int(hsl.h.rounded()))°, saturation \(Int(hsl.s.rounded()))%, \(pct)% of sampled pixels"
    }.joined(separator: "\n")
    let css = candidates.map { "--\($0.c.hex.dropFirst()): \($0.c.hex);" }.joined(separator: "\n")
    // Palette strip PNG (160×200 per swatch, web parity).
    let stripW = max(1, candidates.count * 160)
    let ctx = try gcDrawingContext(width: stripW, height: 200, slug: slug, background: GCImageRGB(r: 255, g: 255, b: 255))
    for (i, e) in candidates.enumerated() {
        ctx.setFillColor(e.c.cgColor)
        ctx.fill(CGRect(x: i * 160, y: 60, width: 160, height: 140))
        gcDrawTextLine(ctx, text: e.c.hex, x: CGFloat(i * 160 + 40), topY: 150, canvasH: 200, fontSize: 14, color: GCImageRGB(r: 17, g: 24, b: 39))
    }
    let strip = try gcFinish(ctx, slug: slug)
    let png = try gcEncode(strip, format: .png, slug: slug)
    let htmlBody = candidates.map { "<div style=\"display:inline-block;width:96px;text-align:center;font:12px system-ui\"><div style=\"height:96px;background:\($0.c.hex)\"></div><code>\($0.c.hex)</code><br>\((Double($0.n) / Double(sampled) * 1000).rounded() / 10)%</div>" }.joined()
    let html = "<div style=\"display:flex;gap:4px\">\(htmlBody)</div>"
    await progress.report(100, "Done")
    return ToolOutput(text: "\(describe)\n\n\(css)",
                      preview: PreviewPayload(kind: .html, html: html, caption: "\(candidates.count) dominant colours"),
                      files: [gcNamedFile("palette.png", data: png, format: .png)],
                      metadata: ["colors": .number(Double(candidates.count)), "dominant": .string(candidates.first?.c.hex ?? "")])
}

// MARK: - Dimensions / metadata

func gcInspectLines(_ decoded: GCImageDecoded, file: NamedBytes, extraFields: [String]?) -> String {
    let mp = (Double(decoded.width * decoded.height) / 1_000_000 * 1000).rounded() / 1000
    var lines = [
        "File: \(file.name)",
        "Type: \(decoded.format?.mime ?? (file.typeIdentifier ?? "unknown"))",
        "Dimensions: \(decoded.width)×\(decoded.height)",
        "Aspect ratio: \(gcSimplifyRatio(decoded.width, decoded.height))",
        "Megapixels: \(mp)",
        "File size: \(file.data.count) bytes",
    ]
    if let extraFields { lines.append(contentsOf: extraFields) }
    return lines.joined(separator: "\n")
}

func gcDimensionsTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let text = gcInspectLines(decoded, file: file, extraFields: nil) + "\nMIME type: \(decoded.format?.mime ?? "unknown")"
    // Web order: name, width, height, aspect, megapixels, size, MIME. Rebuild exact web text.
    let mp = (Double(decoded.width * decoded.height) / 1_000_000 * 1000).rounded() / 1000
    let webText = [
        "\(file.name)", "Width: \(decoded.width) px", "Height: \(decoded.height) px",
        "Aspect ratio: \(gcSimplifyRatio(decoded.width, decoded.height))",
        "Megapixels: \(mp)", "File size: \(file.data.count) bytes",
        "MIME type: \(decoded.format?.mime ?? (file.typeIdentifier ?? "unknown"))",
    ].joined(separator: "\n")
    _ = text
    await progress.report(100, "Done")
    return ToolOutput(text: webText, preview: PreviewPayload.text(webText),
                      metadata: ["width": .number(Double(decoded.width)), "height": .number(Double(decoded.height)),
                                 "megapixels": .number(mp), "aspect": .string(gcSimplifyRatio(decoded.width, decoded.height))])
}

func gcDisplayValue(_ v: Any) -> String {
    if let n = v as? NSNumber {
        let d = n.doubleValue
        return d.truncatingRemainder(dividingBy: 1) == 0 && abs(d) < 9e15 ? String(n.int64Value) : String(d)
    }
    if let s = v as? String { return s }
    if let a = v as? [Any] { return a.map(gcDisplayValue).filter { !$0.isEmpty }.joined(separator: ", ") }
    if let d = v as? Data { return "<\(d.count) bytes>" }
    if let dict = v as? [String: Any] {
        let parts = dict.keys.sorted().compactMap { k -> String? in
            let val = gcDisplayValue(dict[k]!)
            return val.isEmpty ? nil : "\(k): \(val)"
        }
        return parts.joined(separator: "; ")
    }
    return String(describing: v)
}

func gcFlattenProps(_ props: [String: Any]) -> [(key: String, value: String)] {
    var out: [(String, String)] = []
    func walk(_ dict: [String: Any], _ prefix: String) {
        for k in dict.keys.sorted() {
            let v = dict[k]!
            let key = prefix.isEmpty ? k : "\(prefix).\(k)"
            if let sub = v as? [String: Any] {
                if sub.isEmpty { continue }
                // "{Exif}" style keys become plain prefixes (EXIF, TIFF, GPS...).
                let clean = prefix.isEmpty ? k.trimmingCharacters(in: CharacterSet(charactersIn: "{}")) : key
                walk(sub, clean)
            } else {
                let val = gcDisplayValue(v)
                if !val.isEmpty { out.append((key, val)) }
            }
        }
    }
    walk(props, "")
    return out.sorted(by: { $0.0 < $1.0 })
}

func gcMetadataTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let fields = gcFlattenProps(decoded.properties)
    let text = gcInspectLines(decoded, file: file, extraFields: []) + "\n\nEXIF / IPTC / XMP:\n" +
        (fields.isEmpty ? "(no EXIF fields found)" : fields.map { "\($0.key): \($0.value)" }.joined(separator: "\n"))
    await progress.report(100, "Done")
    return ToolOutput(text: text, preview: PreviewPayload.text(text),
                      metadata: ["width": .number(Double(decoded.width)), "height": .number(Double(decoded.height)),
                                 "exifFields": .number(Double(fields.count))])
}

func gcRemoveMetadataTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    try gcCheckCancelled(progress)
    let decoded = try gcDecode(file, slug: slug)
    // Re-encode without properties (ImageIO writes no EXIF/GPS from a bare CGImage).
    let keep: GCImageFormat = (decoded.format == .png || decoded.format == .jpeg) ? (decoded.format ?? .png) : .png
    let data = try gcEncode(decoded.image, format: keep, quality: 1, slug: slug)
    let name = "\(gcBaseName(file.name))-clean.\(keep.ext)"
    await progress.report(100, "Metadata removed")
    return ToolOutput(preview: PreviewPayload(kind: .image, data: data, mime: keep.mime, width: decoded.width, height: decoded.height, caption: name),
                      files: [gcNamedFile(name, data: data, format: keep)],
                      metadata: ["originalBytes": .number(Double(file.data.count)), "strippedBytes": .number(Double(data.count)), "method": .string("re-encode without properties")],
                      notice: "Pixels were re-encoded without metadata properties (no EXIF or GPS is written).")
}

// MARK: - ASCII

func gcAsciiTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let ramps: [String: String] = ["standard": " .:-=+*#%@", "blocks": " ░▒▓█", "binary": " 01", "minimal": " .#@"]
    let style = gcOptString(input, "style", "standard").lowercased()
    let ramp = [Character](ramps[style] ?? ramps["standard"]!)
    let columns = gcClampInt(gcOptDouble(input, "columns", 100), 10, 400)
    let defaultRows = Double(columns) * Double(decoded.height) / Double(max(1, decoded.width)) / 2
    let rows = gcClampInt(gcOptDouble(input, "rows", defaultRows), 5, 300)
    let small = try gcResize(decoded.image, targetW: columns, targetH: rows, mode: "stretch",
                             background: GCImageRGB(r: 255, g: 255, b: 255), slug: slug)
    let (_, _, px) = try gcPixels(of: small, slug: slug)
    var lines: [String] = []
    for y in 0..<rows {
        if y % 64 == 0 { try gcCheckCancelled(progress) }
        var line = ""
        for x in 0..<columns {
            let p = (y * columns + x) * 4
            // gcResize fills background for stretch? No: gcResize fills bg always (stretch draws over full rect).
            if px[p + 3] < 128 { line.append(" "); continue }
            let lum = (0.2126 * Double(px[p]) + 0.7152 * Double(px[p + 1]) + 0.0722 * Double(px[p + 2])) / 255
            line.append(ramp[min(ramp.count - 1, Int((lum * Double(ramp.count - 1)).rounded()))])
        }
        lines.append(line)
    }
    let text = lines.joined(separator: "\n")
    func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
    let html = "<!doctype html>\n<html lang=\"en\"><head><meta charset=\"UTF-8\"><title>ASCII art</title></head><body><pre style=\"background:#111820;color:#e6edf3;line-height:0.8;font-size:10px;padding:16px;overflow:auto\">\(esc(text))</pre></body></html>\n"
    await progress.report(100, "ASCII art ready")
    return ToolOutput(text: text,
                      preview: PreviewPayload(kind: .text, text: text, html: html, caption: "\(columns)×\(rows) characters"),
                      metadata: ["columns": .number(Double(columns)), "rows": .number(Double(rows)),
                                 "style": .string(style), "characters": .number(Double(text.count))])
}

// MARK: - Base64 / viewer

func gcDataURI(data: Data, mime: String) -> String {
    "data:\(mime);base64,\(data.base64EncodedString())"
}

func gcBase64Tool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    try gcCheckCancelled(progress)
    // Validate it decodes (web embeds the uploaded blob as-is; corrupt files still embed, but native parity:
    // reject undecodable bytes honestly rather than emit a broken data URI).
    _ = try gcDecode(file, slug: slug)
    await progress.report(40, "Encoding base64")
    let mime = gcFormatOpt(input, .png).mime
    let detected = (try? gcDecode(file, slug: slug))?.format?.mime ?? mime
    let uri = gcDataURI(data: file.data, mime: detected)
    let css = "background-image: url(\"\(uri)\");"
    let html = "<img src=\"\(uri)\" alt=\"Embedded image\">"
    let text = input.options.bool("css", default: false) ? css : uri
    await progress.report(100, "Done")
    return ToolOutput(text: text,
                      preview: PreviewPayload.text(String(uri.prefix(400)) + (uri.count > 400 ? "…" : "")),
                      metadata: ["bytes": .number(Double(file.data.count)), "dataUriBytes": .number(Double(uri.count)), "mime": .string(detected)],
                      notice: input.options.bool("html", default: false) ? nil : nil)
        .withHTML(input.options.bool("html", default: false) ? html : nil)
}

func gcViewerTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let files = try gcRequireFiles(input, slug: slug, min: 1, max: 200)
    var figures: [String] = []
    for (i, file) in files.enumerated() {
        try gcCheckCancelled(progress)
        let decoded = try gcDecode(file, slug: slug)
        let png = try gcEncode(decoded.image, format: .png, slug: slug)
        let uri = gcDataURI(data: png, mime: "image/png")
        let name = file.name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        figures.append("<figure><img src=\"\(uri)\" alt=\"\(name)\"><figcaption>\(name) — \(decoded.width)×\(decoded.height)</figcaption></figure>")
        await progress.report(Double(20 + (i + 1) * 70 / files.count), "Prepared \(i + 1)/\(files.count)")
    }
    let html = "<!doctype html><html><head><meta charset=\"utf-8\"><title>Image viewer</title><style>body{margin:0;background:#141922;color:#eef2f7;font:15px/1.5 system-ui,sans-serif;display:grid;place-items:center;min-height:100vh}figure{margin:0;text-align:center;max-width:96vw}img{max-width:96vw;max-height:80vh;object-fit:contain;border-radius:8px}figcaption{opacity:.8;padding:12px}</style></head><body><main>\(figures.joined(separator: "\n"))</main></body></html>"
    let data = Data(html.utf8)
    return ToolOutput(preview: PreviewPayload(kind: .html, html: html, caption: "\(files.count) image\(files.count == 1 ? "" : "s")"),
                      files: [NamedBytes(name: "image-viewer.html", data: data, typeIdentifier: "public.html")],
                      metadata: ["images": .number(Double(files.count))],
                      notice: "Use the workspace arrow keys to move between images when a viewer surface is available.")
}

// MARK: - Watermark

func gcWatermarkTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    var text = gcOptString(input, "text")
    if text.trimmingCharacters(in: .whitespaces).isEmpty { text = gcOptString(input, "watermark") }
    if text.trimmingCharacters(in: .whitespaces).isEmpty, let t = input.text { text = t }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw gcInvalid(slug, "Enter watermark text.") }
    let mode = gcOptString(input, "mode", "stamp").lowercased()
    let width = decoded.width, height = decoded.height
    let ctx = try gcDrawingContext(width: width, height: height, slug: slug, background: nil)
    ctx.draw(decoded.image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let fontSize = gcOptDouble(input, "fontSize", max(20, Double(width) * 0.055))
    let color = gcColorOpt(input, "color", "#ffffff")
    let opacity = min(1, max(0, gcOptDouble(input, "opacity", 0.35)))
    if mode == "text" {
        let rotation = gcOptDouble(input, "rotation", 0)
        let pos = gcOptString(input, "position", "bottom").lowercased()
        let x = gcHas(input, "x") ? gcOptDouble(input, "x", Double(width) / 2) : Double(width) / 2
        var yTop = height - Int(fontSize) - 10
        if pos == "top" { yTop = 10 }
        else if pos == "center" { yTop = (height - Int(fontSize)) / 2 }
        else if pos == "custom" && gcHas(input, "y") { yTop = Int(gcOptDouble(input, "y", Double(yTop))) }
        ctx.saveGState()
        if rotation != 0 {
            ctx.translateBy(x: CGFloat(x), y: CGFloat(height - (yTop + Int(fontSize) / 2)))
            ctx.rotate(by: CGFloat(-rotation * Double.pi / 180))
            ctx.translateBy(x: CGFloat(-x), y: CGFloat(-(height - (yTop + Int(fontSize) / 2))))
        }
        let label = input.options.bool("uppercase", default: true) ? trimmed.uppercased() : trimmed
        // Centered: measure and offset.
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, CGFloat(fontSize), nil)
        let attr = CFAttributedStringCreate(nil, label as CFString, [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color.cgColor] as CFDictionary)!
        let lineW = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attr), nil, nil, nil))
        gcDrawTextLine(ctx, text: label, x: CGFloat(x) - lineW / 2, topY: CGFloat(yTop), canvasH: CGFloat(height),
                       fontSize: CGFloat(fontSize), color: color, alpha: min(1, max(0, gcOptDouble(input, "opacity", 1))))
        ctx.restoreGState()
    } else {
        let rotation = gcOptDouble(input, "rotation", -30)
        let tile = gcHas(input, "tile") ? input.options.bool("tile", default: true) : true
        let spacingOpt = gcOptDouble(input, "spacing", 0)
        let spacing = max(fontSize * 1.4, spacingOpt > 0 ? spacingOpt : fontSize * 2)
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        ctx.rotate(by: CGFloat(-rotation * Double.pi / 180))
        ctx.translateBy(x: CGFloat(-width) / 2, y: CGFloat(-height) / 2)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, CGFloat(fontSize), nil)
        let attr = CFAttributedStringCreate(nil, trimmed as CFString, [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color.cgColor] as CFDictionary)!
        let lineW = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attr), nil, nil, nil))
        if !tile {
            let x = CGFloat(width) / 2 - lineW / 2
            gcDrawTextLine(ctx, text: trimmed, x: x, topY: CGFloat(height) / 2 - CGFloat(fontSize) / 2,
                           canvasH: CGFloat(height), fontSize: CGFloat(fontSize), color: color, alpha: opacity)
        } else {
            let diagonal = sqrt(Double(width * width + height * height))
            var yy = -diagonal / 2
            while yy < diagonal / 2 {
                var xx = -diagonal / 2
                while xx < diagonal / 2 {
                    gcDrawTextLine(ctx, text: trimmed, x: CGFloat(xx) - lineW / 2, topY: CGFloat(-yy),
                                   canvasH: CGFloat(height), fontSize: CGFloat(fontSize), color: color, alpha: opacity)
                    xx += spacing
                }
                yy += spacing
            }
        }
        ctx.restoreGState()
    }
    let result = try gcFinish(ctx, slug: slug)
    let format = gcFormatOpt(input, .png)
    let data = try gcEncode(result, format: format, quality: gcQuality(input, 0.95), slug: slug)
    await progress.report(100, "Done")
    return gcImageOutput(data: data, format: format, name: "\(gcBaseName(file.name))-edited.\(format.ext)", width: width, height: height,
                         metadata: ["text": .string(trimmed), "mode": .string(mode)])
}

// MARK: - Split

func gcSplitTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let rows = gcClampInt(gcOptDouble(input, "rows", 3), 1, 100)
    let columns = gcClampInt(gcOptDouble(input, "columns", 3), 1, 100)
    let tileW = decoded.width / columns, tileH = decoded.height / rows
    guard tileW >= 1 && tileH >= 1 else { throw gcInvalid(slug, "The image is too small for that grid.") }
    let format = gcFormatOpt(input, .png)
    try gcAssertEncodable(format, slug: slug)
    var outputs: [(name: String, data: Data, format: GCImageFormat)] = []
    for r in 0..<rows {
        for c in 0..<columns {
            try gcCheckCancelled(progress)
            let tile = try gcCropPixels(image: decoded.image, x: c * tileW, y: r * tileH, w: tileW, h: tileH, slug: slug)
            let data = try gcEncode(tile, format: format, quality: gcQuality(input, 0.95), slug: slug)
            let label = String(format: "tile-%02d-%02d", r + 1, c + 1)
            outputs.append(("\(label).\(format.ext)", data, format))
        }
    }
    await progress.report(100, "Done")
    let first = outputs[0]
    return ToolOutput(preview: PreviewPayload(kind: .image, data: first.data, mime: format.mime, width: tileW, height: tileH, caption: first.name),
                      files: outputs.map { gcNamedFile($0.name, data: $0.data, format: $0.format) },
                      metadata: ["rows": .number(Double(rows)), "columns": .number(Double(columns)),
                                 "tiles": .number(Double(outputs.count)), "tileWidth": .number(Double(tileW)), "tileHeight": .number(Double(tileH))])
}

// MARK: - Remove background (color key)

func gcColorKeyPixels(_ px: inout [UInt8], w: Int, h: Int, target: GCImageRGB, tolerance: Double, feather: Double,
                      contiguous: Bool, spill: Bool, progress: ProgressSink, slug: String) throws {
    func dist(_ p: Int) -> Double {
        let dr = Double(Int(px[p]) - Int(target.r)), dg = Double(Int(px[p + 1]) - Int(target.g)), db = Double(Int(px[p + 2]) - Int(target.b))
        return (dr * dr + dg * dg + db * db).squareRoot()
    }
    var mask: [UInt8]? = nil
    if contiguous {
        var m = [UInt8](repeating: 0, count: w * h)
        var stack: [Int] = []
        func push(_ x: Int, _ y: Int) {
            guard x >= 0, y >= 0, x < w, y < h else { return }
            let idx = y * w + x
            if m[idx] != 0 { return }
            if dist(idx * 4) <= tolerance { m[idx] = 1; stack.append(idx) }
        }
        for x in 0..<w { push(x, 0); push(x, h - 1) }
        for y in 0..<h { push(0, y); push(w - 1, y) }
        var visited = 0
        while let idx = stack.popLast() {
            visited += 1
            if visited % 4096 == 0 { try gcCheckCancelled(progress) }
            let x = idx % w, y = idx / w
            push(x + 1, y); push(x - 1, y); push(x, y + 1); push(x, y - 1)
        }
        mask = m
    }
    for idx in 0..<(w * h) {
        if idx % 4096 == 0 { try gcCheckCancelled(progress) }
        if let mask, mask[idx] == 0 { continue }
        let p = idx * 4
        let d = dist(p)
        let factor: Double
        if d <= tolerance { factor = 0 }
        else if feather <= 0 || d >= tolerance + feather { factor = 1 }
        else { factor = (d - tolerance) / feather }
        if factor < 1 {
            if spill && target.g > target.r && target.g > target.b {
                let cap = max(Int(px[p]), Int(px[p + 2])) + 12
                if Int(px[p + 1]) > cap { px[p + 1] = UInt8(min(255, cap)) }
            }
            px[p + 3] = UInt8(Double(px[p + 3]) * factor)
        }
    }
}

func gcRemoveBackgroundTool(slug: String, input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
    let file = try gcRequireFiles(input, slug: slug, min: 1, max: 1)[0]
    let decoded = try gcDecode(file, slug: slug)
    let mode: String = gcHas(input, "mode") ? gcOptString(input, "mode").lowercased()
        : (slug == "remove-white-background" ? "white" : slug == "green-screen-remover" ? "green" : slug == "signature-extractor" ? "signature" : "plain")
    let (w, h, rawPx) = try gcPixels(of: decoded.image, slug: slug)
    var px = rawPx
    var cropRect: (x: Int, y: Int, w: Int, h: Int)?
    if mode == "green" {
        let key = gcOptString(input, "key", "green").lowercased()
        let colorName = gcOptString(input, "color", key == "blue" ? "#0000ff" : "#00ff00")
        try gcColorKeyPixels(&px, w: w, h: h, target: gcParseColor(colorName, fallback: GCImageRGB(r: 0, g: 255, b: 0)),
                             tolerance: gcOptDouble(input, "tolerance", 60), feather: gcOptDouble(input, "feather", 30),
                             contiguous: false, spill: true, progress: progress, slug: slug)
    } else if mode == "signature" {
        let threshold = gcOptDouble(input, "threshold", 170)
        var minX = w, minY = h, maxX = -1, maxY = -1
        for yy in 0..<h {
            if yy % 64 == 0 { try gcCheckCancelled(progress) }
            for xx in 0..<w {
                let p = (yy * w + xx) * 4
                let lum = 0.2126 * Double(px[p]) + 0.7152 * Double(px[p + 1]) + 0.0722 * Double(px[p + 2])
                if lum < threshold {
                    minX = min(minX, xx); minY = min(minY, yy); maxX = max(maxX, xx); maxY = max(maxY, yy)
                }
            }
        }
        guard maxX >= 0 else { throw gcInvalid(slug, "No signature-like ink was found. Use a well-lit photo of dark handwriting on a light sheet.") }
        let pad = max(2, Int(Double(min(w, h)) * 0.01))
        let bx = max(0, minX - pad), by = max(0, minY - pad)
        let bw = min(w, maxX + pad + 1) - bx, bh = min(h, maxY + pad + 1) - by
        if bw > Int(Double(w) * 0.98) || bh > Int(Double(h) * 0.98) {
            throw gcInvalid(slug, "No signature-like ink was found. Use a well-lit photo of dark handwriting on a light sheet.")
        }
        cropRect = (bx, by, bw, bh)
        try gcColorKeyPixels(&px, w: w, h: h, target: GCImageRGB(r: 255, g: 255, b: 255),
                             tolerance: gcOptDouble(input, "tolerance", 45), feather: 20,
                             contiguous: false, spill: false, progress: progress, slug: slug)
    } else {
        let tolDefault = mode == "white" ? 32.0 : 40.0
        try gcColorKeyPixels(&px, w: w, h: h, target: gcColorOpt(input, "color", "#ffffff"),
                             tolerance: gcOptDouble(input, "tolerance", tolDefault), feather: gcOptDouble(input, "feather", 12),
                             contiguous: input.options.bool("contiguous", default: false), spill: false, progress: progress, slug: slug)
    }
    var result = try gcImageFromPixels(w: w, h: h, bytes: px, slug: slug)
    if let r = cropRect {
        result = try gcCropPixels(image: result, x: r.x, y: r.y, w: r.w, h: r.h, slug: slug)
    }
    let format = gcFormatOpt(input, .png)
    let data = try gcEncode(result, format: format, quality: gcQuality(input, 0.95), slug: slug)
    await progress.report(100, "Background removed")
    return gcImageOutput(data: data, format: format, name: "\(gcBaseName(file.name))-edited.\(format.ext)",
                         width: result.width, height: result.height,
                         metadata: ["mode": .string(mode)])
}

extension ToolOutput {
    func withHTML(_ html: String?) -> ToolOutput {
        guard let html else { return self }
        var copy = self
        if var preview = copy.preview {
            preview = PreviewPayload(kind: preview.kind, text: preview.text, html: html, data: preview.data,
                                     mime: preview.mime, width: preview.width, height: preview.height, caption: preview.caption)
            copy.preview = preview
        }
        return copy
    }
}
