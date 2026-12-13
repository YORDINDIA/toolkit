import Foundation
import CoreGraphics
import CoreImage
import ImageIO

// MARK: - Photo editor engine subset (web photo-editor.ts pipeline; interactive surface is app work)

func ggCropImage(_ source: CGImage, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat) throws -> CGImage {
    let ctx = try ggMakeContext(Int(w), Int(h))
    // Place source so dest top-left shows source top-origin (x,yTop)
    let rect = CGRect(x: -x, y: h + yTop - CGFloat(source.height), width: CGFloat(source.width), height: CGFloat(source.height))
    ctx.draw(source, in: rect)
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Crop failed.") }
    return img
}

func ggTransformImage(_ source: CGImage, degrees: Double, flipH: Bool, flipV: Bool, background: String = "#ffffff") throws -> CGImage {
    var deg = degrees.truncatingRemainder(dividingBy: 360); if deg < 0 { deg += 360 }
    let swap = deg.truncatingRemainder(dividingBy: 180) != 0
    let tw = swap ? source.height : source.width
    let th = swap ? source.width : source.height
    let ctx = try ggMakeContext(tw, th)
    ctx.setFillColor(ggChromeColor(background)); ctx.fill(CGRect(x: 0, y: 0, width: tw, height: th))
    ctx.translateBy(x: CGFloat(tw) / 2, y: CGFloat(th) / 2)
    ctx.rotate(by: CGFloat(-deg * Double.pi / 180))
    ctx.scaleBy(x: flipH ? -1 : 1, y: flipV ? -1 : 1)
    let rect = CGRect(x: -CGFloat(source.width) / 2, y: -CGFloat(source.height) / 2, width: CGFloat(source.width), height: CGFloat(source.height))
    ctx.draw(source, in: rect)
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Transform failed.") }
    return img
}

func ggApplyEffect(_ image: CGImage, effect: String, o: OptionBag, slug: String) throws -> CGImage {
    let e = effect.lowercased()
    func px(_ f: (inout [UInt8]) -> Void) throws -> CGImage {
        try ggApplyPixels(image) { b0 in var b = b0; f(&b); return b }
    }
    switch e {
    case "none": return image
    case "grayscale", "noir":
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let y = UInt8(ggClamp(0.299 * Double(b[i]) + 0.587 * Double(b[i + 1]) + 0.114 * Double(b[i + 2]), 0, 255))
                b[i] = y; b[i + 1] = y; b[i + 2] = y
            }
        }
    case "sepia", "warm":
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let r = Double(b[i]), g = Double(b[i + 1]), bl = Double(b[i + 2])
                b[i] = UInt8(ggClamp(0.393 * r + 0.769 * g + 0.189 * bl, 0, 255))
                b[i + 1] = UInt8(ggClamp(0.349 * r + 0.686 * g + 0.168 * bl, 0, 255))
                b[i + 2] = UInt8(ggClamp(0.272 * r + 0.534 * g + 0.131 * bl, 0, 255))
            }
        }
    case "invert":
        return try px { b in for i in stride(from: 0, to: b.count, by: 4) { b[i] = 255 - b[i]; b[i + 1] = 255 - b[i + 1]; b[i + 2] = 255 - b[i + 2] } }
    case "solarize":
        let amount = ggNum(o, "amount", 0.5, 0, 1)
        let cutoff = ggClamp(amount, 0, 255) > 1 ? amount : amount * 255
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                for c in 0..<3 { let v = Double(b[i + c]); b[i + c] = UInt8(v >= cutoff ? 255 - v : v) }
            }
        }
    case "posterize":
        let levels = max(2.0, ggNum(o, "levels", 4, 2, 32))
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                for c in 0..<3 {
                    let v = Double(b[i + c]) / 255
                    let q = floor(v * (levels - 1) + 0.5) / (levels - 1)
                    b[i + c] = UInt8(ggClamp(q * 255, 0, 255))
                }
            }
        }
    case "threshold":
        let t = ggClamp(ggNum(o, "amount", 0.5, 0, 1), 0, 1) * 255
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let y = 0.299 * Double(b[i]) + 0.587 * Double(b[i + 1]) + 0.114 * Double(b[i + 2])
                let v: UInt8 = y >= t ? 255 : 0
                b[i] = v; b[i + 1] = v; b[i + 2] = v
            }
        }
    case "gamma":
        let gamma = ggNum(o, "gamma", 1.5, 0.1, 5)
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                for c in 0..<3 { b[i + c] = UInt8(ggClamp(pow(Double(b[i + c]) / 255, 1.0 / gamma) * 255, 0, 255)) }
            }
        }
    case "hue":
        let shift = ggNum(o, "hue", ggNum(o, "amount", 60, -360, 360), -360, 360)
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let hsl = ggRGBToHSL(GGRGB(r: Double(b[i]), g: Double(b[i + 1]), b: Double(b[i + 2])))
                var h = hsl.h + shift; while h < 0 { h += 360 }; while h >= 360 { h -= 360 }
                let out = ggHSLToRGB(h: h, s: hsl.s, l: hsl.l)
                b[i] = UInt8(out.r); b[i + 1] = UInt8(out.g); b[i + 2] = UInt8(out.b)
            }
        }
    case "colorblind":
        let m = ggCBMatrix(ggStr(o, "type", "deuteranopia"))
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let r = Double(b[i]), g = Double(b[i + 1]), bl = Double(b[i + 2])
                b[i] = UInt8(ggClamp(m[0][0] * r + m[0][1] * g + m[0][2] * bl, 0, 255))
                b[i + 1] = UInt8(ggClamp(m[1][0] * r + m[1][1] * g + m[1][2] * bl, 0, 255))
                b[i + 2] = UInt8(ggClamp(m[2][0] * r + m[2][1] * g + m[2][2] * bl, 0, 255))
            }
        }
    case "blur":
        let radius = ggNum(o, "radius", 8, 0.5, 100)
        guard let f = CIFilter(name: "CIGaussianBlur") else { throw EngineError.unsupported(slug: slug, reason: "codec: blur filter unavailable.") }
        let ci = CIImage(cgImage: image)
        f.setValue(ci, forKey: kCIInputImageKey); f.setValue(radius, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage, let cg = CIContext(options: nil).createCGImage(out, from: ci.extent) else {
            throw EngineError.ioFailure(message: "Blur failed.")
        }
        return cg
    case "duotone":
        let dark = ggParseColor(ggStr(o, "color", "#111827"))
        let light = ggParseColor(ggStr(o, "lightColor", "#f6f3ec"))
        return try px { b in
            for i in stride(from: 0, to: b.count, by: 4) {
                let t = (0.299 * Double(b[i]) + 0.587 * Double(b[i + 1]) + 0.114 * Double(b[i + 2])) / 255
                b[i] = UInt8(ggClamp(dark.r + (light.r - dark.r) * t, 0, 255))
                b[i + 1] = UInt8(ggClamp(dark.g + (light.g - dark.g) * t, 0, 255))
                b[i + 2] = UInt8(ggClamp(dark.b + (light.b - dark.b) * t, 0, 255))
            }
        }
    default:
        throw ggInvalid(slug, "Unknown effect \"\(effect)\". Supported: grayscale, sepia, invert, solarize, posterize, threshold, gamma, hue, colorblind, blur, duotone.")
    }
}

struct GGPhotoEditorEngine: ToolEngine {
    let slug = "photo-editor"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let file = try ggFirstFile(input, slug: slug)
        var img = try ggDecodeImage(file.data, slug: slug)
        // Crop by aspect "W:H" or explicit rect
        var cropRect: (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)? = nil
        if let asp = ggNumOpt(o, "aspectRatio") ?? ggNumOpt(o, "aspect") {
            _ = asp
        }
        let aspectStr = ggStr(o, "aspect", "")
        var aspectVal: Double? = nil
        if !aspectStr.isEmpty {
            let parts = aspectStr.split(separator: ":")
            if parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]), a > 0, b > 0 { aspectVal = a / b }
            else if let a = Double(aspectStr), a > 0 { aspectVal = a }
        }
        if aspectVal == nil, let n = ggNumOpt(o, "aspect"), n > 0 { aspectVal = n }
        if aspectVal != nil || ggHas(o, "cropWidth") || ggHas(o, "cropHeight") {
            let W = CGFloat(img.width), H = CGFloat(img.height)
            var rx: CGFloat = 0, ry: CGFloat = 0, rw = W, rh = H
            if let ar = aspectVal {
                if Double(W / H) > ar { rw = H * CGFloat(ar); rx = (W - rw) / 2 } else { rh = W / CGFloat(ar); ry = (H - rh) / 2 }
            }
            if let x = ggNumOpt(o, "x") { rx = CGFloat(ggClamp(x, 0, Double(W))) }
            if let y = ggNumOpt(o, "y") { ry = CGFloat(ggClamp(y, 0, Double(H))) }
            if let cw = ggNumOpt(o, "cropWidth") { rw = CGFloat(ggClamp(cw, 1, Double(W) - Double(rx))) }
            if let ch = ggNumOpt(o, "cropHeight") { rh = CGFloat(ggClamp(ch, 1, Double(H) - Double(ry))) }
            cropRect = (rx, ry, rw, rh)
        }
        if let cr = cropRect, cr.w >= 1, cr.h >= 1 {
            img = try ggCropImage(img, x: cr.x, yTop: cr.y, w: cr.w, h: cr.h)
        }
        let degrees = ggNum(o, "degrees", 0, -360, 360)
        let flipH = ggBool(o, "flipH", false), flipV = ggBool(o, "flipV", false)
        if degrees != 0 || flipH || flipV {
            img = try ggTransformImage(img, degrees: degrees, flipH: flipH, flipV: flipV, background: ggStr(o, "background", "#ffffff"))
        }
        if ggHas(o, "width") || ggHas(o, "height") {
            let twF = ggNum(o, "width", Double(img.width), 1, 16384)
            let thF = ggHas(o, "height") ? ggNum(o, "height", Double(img.height), 1, 16384) : Double(img.height) * twF / Double(img.width)
            let tw = Int(ggRoundHalfUp(twF)), th = Int(ggRoundHalfUp(thF))
            // cover-fit into tw x th
            let scale = max(Double(tw) / Double(img.width), Double(th) / Double(img.height))
            let dw = Double(img.width) * scale, dh = Double(img.height) * scale
            let ctx = try ggMakeContext(tw, th)
            ctx.setFillColor(ggChromeColor("#ffffff")); ctx.fill(CGRect(x: 0, y: 0, width: tw, height: th))
            ggDrawImageTop(ctx, img, x: CGFloat((Double(tw) - dw) / 2), yTop: CGFloat((Double(th) - dh) / 2), w: CGFloat(dw), h: CGFloat(dh), canvasH: CGFloat(th))
            if let r = ctx.makeImage() { img = r }
        }
        // Numeric adjustments (surface-independent subset)
        let hasAdjust = ggHas(o, "brightness") || ggHas(o, "contrast") || ggHas(o, "saturation")
        if hasAdjust {
            let bright = ggNum(o, "brightness", 0, -255, 255)
            let contrast = ggNum(o, "contrast", 0, -255, 255)
            let sat = ggNum(o, "saturation", 0, -255, 255)
            img = try ggApplyPixels(img) { b0 in
                var b = b0
                let cf = (259 * (contrast + 255)) / (255 * (259 - contrast) + 1e-9)
                for i in stride(from: 0, to: b.count, by: 4) {
                    var r = Double(b[i]) + bright, g = Double(b[i + 1]) + bright, bl = Double(b[i + 2]) + bright
                    if contrast != 0 { r = cf * (r - 128) + 128; g = cf * (g - 128) + 128; bl = cf * (bl - 128) + 128 }
                    if sat != 0 {
                        let gray = 0.299 * r + 0.587 * g + 0.114 * bl
                        let f = 1 + sat / 255
                        r = gray + (r - gray) * f; g = gray + (g - gray) * f; bl = gray + (bl - gray) * f
                    }
                    b[i] = UInt8(ggClamp(r, 0, 255)); b[i + 1] = UInt8(ggClamp(g, 0, 255)); b[i + 2] = UInt8(ggClamp(bl, 0, 255))
                }
                return b
            }
        }
        if ggHas(o, "effect"), !ggStr(o, "effect", "none").isEmpty, ggStr(o, "effect") != "none" {
            img = try ggApplyEffect(img, effect: ggStr(o, "effect"), o: o, slug: slug)
        }
        if ggHas(o, "filter"), !ggStr(o, "filter").isEmpty {
            img = try ggApplyEffect(img, effect: ggStr(o, "filter"), o: o, slug: slug)
        }
        if !ggStr(o, "text", "").trimmingCharacters(in: .whitespaces).isEmpty {
            let text = ggStr(o, "text")
            img = try ggDrawOnImageCopy(img, slug: slug) { ctx, W, H in
                ggDrawTextOverlay(ctx, canvasW: W, canvasH: H, text: text, position: ggStr(o, "position", "bottom"),
                                  fontSize: CGFloat(ggNum(o, "fontSize", max(18, Double(H) * 0.05), 1, 2000)),
                                  color: ggChromeColor(ggStr(o, "textColor", "#ffffff")), uppercase: ggBool(o, "uppercase", true),
                                  background: ggChromeColor(ggStr(o, "textBackground", "#111827")), backgroundAlpha: ggNum(o, "backgroundOpacity", 0.72, 0, 1))
            }
        }
        if ggBool(o, "frame", false) || (ggNumOpt(o, "border") ?? 0) != 0 {
            img = try ggFrameCanvas(source: img, padding: ggNum(o, "padding", 16, 0, 200), border: ggNum(o, "border", 8, 0, 100),
                                    borderColor: ggStr(o, "borderColor", "#1b2430"), background: ggStr(o, "frameBackground", "#f3f0e8"),
                                    radius: ggNum(o, "radius", 0, 0, 500), shadowBlur: ggNum(o, "shadowBlur", 18, 0, 100), slug: slug)
        }
        let fmtRaw = ggStr(o, "format", "png").lowercased()
        if fmtRaw == "webp" { throw EngineError.unsupported(slug: slug, reason: "codec: WebP encoding is unavailable in ImageIO on this platform.") }
        let fmt = fmtRaw == "jpg" ? "jpeg" : (["png", "jpeg", "bmp", "tiff"].contains(fmtRaw) ? fmtRaw : "png")
        let quality = ggNum(o, "quality", 0.95, 0.01, 1)
        let base = (file.name as NSString).deletingPathExtension
        let ext = fmt == "jpeg" ? "jpg" : fmt
        do {
            return try ggImageOutput(slug: slug, image: img, name: "\(base)-edited.\(ext)", format: fmt, quality: quality, metadata: ["format": .string(ext)])
        } catch let e as EngineError {
            if e.code == "unsupported" { throw EngineError.unsupported(slug: slug, reason: e.errorDescription ?? "codec") }
            throw e
        }
    }
}

// MARK: - Social image maker (web social/helpers/image.ts PRESETS, exact dimensions)

struct GGSocialPreset { var id: String; var label: String; var width: Int; var height: Int; var safe: (top: Int, right: Int, bottom: Int, left: Int)?; var hint: String? }
let ggSocialPresets: [String: GGSocialPreset] = [
    "instagram-post-image": .init(id: "instagram-post-image", label: "Instagram post", width: 1080, height: 1080, safe: nil, hint: nil),
    "instagram-story-image": .init(id: "instagram-story-image", label: "Instagram story", width: 1080, height: 1920, safe: (250, 40, 340, 40), hint: "Keep text inside the central safe area."),
    "x-post-image": .init(id: "x-post-image", label: "X / Twitter post", width: 1600, height: 900, safe: nil, hint: nil),
    "x-header-image": .init(id: "x-header-image", label: "X / Twitter header", width: 1500, height: 500, safe: (0, 0, 0, 170), hint: "Avatar overlaps the lower-left region."),
    "linkedin-post-image": .init(id: "linkedin-post-image", label: "LinkedIn post", width: 1200, height: 627, safe: nil, hint: nil),
    "linkedin-banner-image": .init(id: "linkedin-banner-image", label: "LinkedIn banner", width: 1584, height: 396, safe: (20, 60, 20, 200), hint: "Your profile picture covers the lower-left area."),
    "youtube-thumbnail-image": .init(id: "youtube-thumbnail-image", label: "YouTube thumbnail", width: 1280, height: 720, safe: nil, hint: "Use fewer than 7 words for readability on mobile."),
    "youtube-banner-image": .init(id: "youtube-banner-image", label: "YouTube banner", width: 2560, height: 1440, safe: (289, 507, 289, 507), hint: "Central 1546×423 area is safe on all devices."),
    "profile-picture-maker": .init(id: "profile-picture-maker", label: "Profile picture", width: 800, height: 800, safe: nil, hint: nil),
    "social-image-maker": .init(id: "social-image-maker", label: "Custom social image", width: 1200, height: 630, safe: nil, hint: nil),
    "social-image-resizer": .init(id: "social-image-resizer", label: "Resized social image", width: 1080, height: 1080, safe: nil, hint: nil),
]

struct GGSocialEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let platform = ggStr(o, "platform", slug)
        let preset = ggSocialPresets[platform] ?? ggSocialPresets[slug] ?? ggSocialPresets["social-image-maker"]!
        let width = Int(ggClamp(ggNum(o, "width", Double(preset.width), 64, 4096), 64, 4096))
        let height = Int(ggClamp(ggNum(o, "height", Double(preset.height), 64, 4096), 64, 4096))
        let ctx = try ggMakeContext(width, height)
        let W = CGFloat(width), H = CGFloat(height)
        let bgStr = ggStr(o, "background", "#111827")
        ggFillTop(ctx, ggChromeColor(bgStr), x: 0, yTop: 0, w: W, h: H, canvasH: H)
        if let file = input.files.first, let src = try? ggDecodeImage(file.data, slug: slug) {
            let scale = max(W / CGFloat(src.width), H / CGFloat(src.height))
            let dw = CGFloat(src.width) * scale, dh = CGFloat(src.height) * scale
            ggDrawImageTop(ctx, src, x: (W - dw) / 2, yTop: (H - dh) / 2, w: dw, h: dh, canvasH: H)
        }
        let overlay = ggNum(o, "overlay", 0, 0, 1)
        if overlay > 0 {
            ggFillTop(ctx, ggCGColor(GGRGB(r: 0, g: 0, b: 0), alpha: overlay), x: 0, yTop: 0, w: W, h: H, canvasH: H)
        }
        let safe = preset.safe
        let textLeft = CGFloat(safe?.left ?? Int(ggRoundHalfUp(W * 0.07)))
        let textRight = CGFloat(safe?.right ?? Int(ggRoundHalfUp(W * 0.07)))
        let maxWidth = max(20, W - textLeft - textRight)
        let headline = ggStr(o, "headline", "")
        let subline = ggStr(o, "subline", "")
        let align = ggStr(o, "align", "left")
        let anchor: CGFloat = align == "center" ? W / 2 : align == "right" ? W - textRight : textLeft
        var y = CGFloat(safe?.top ?? Int(ggRoundHalfUp(H * 0.35)))
        let headlineSize = CGFloat(Int(ggRoundHalfUp(ggNum(o, "headlineSize", min(Double(width) / 10, 96), 1, 2000))))
        if !headline.trimmingCharacters(in: .whitespaces).isEmpty {
            let font = ggFont(size: headlineSize, bold: true)
            let lines = ggWrapLines(headline, font: font, maxWidth: maxWidth)
            for line in lines.prefix(6) {
                // web fillText y is baseline (top-origin)
                ggDrawLine(ctx, line, font: font, color: ggChromeColor(ggStr(o, "color", "#ffffff")), x: anchor, baselineY: H - y, align: align == "center" || align == "right" || align == "left" ? align : "left")
                y += headlineSize * 1.15
            }
            if !subline.trimmingCharacters(in: .whitespaces).isEmpty {
                let subSize = CGFloat(Int(ggRoundHalfUp(ggNum(o, "sublineSize", max(18, Double(headlineSize) * 0.38), 1, 2000))))
                let sfont = ggFont(size: subSize, bold: false)
                for line in ggWrapLines(subline, font: sfont, maxWidth: maxWidth).prefix(4) {
                    ggDrawLine(ctx, line, font: sfont, color: ggChromeColor(ggStr(o, "sublineColor", "#d1d5db")), x: anchor, baselineY: H - y, align: align)
                    y += subSize * 1.35
                }
            }
        } else if !subline.trimmingCharacters(in: .whitespaces).isEmpty {
            let subSize = CGFloat(Int(ggRoundHalfUp(ggNum(o, "sublineSize", 24, 1, 2000))))
            let sfont = ggFont(size: subSize, bold: false)
            for line in ggWrapLines(subline, font: sfont, maxWidth: maxWidth).prefix(4) {
                ggDrawLine(ctx, line, font: sfont, color: ggChromeColor(ggStr(o, "sublineColor", "#d1d5db")), x: anchor, baselineY: H - y, align: align)
                y += subSize * 1.35
            }
        }
        guard var img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Social render failed.") }
        if preset.id == "profile-picture-maker" {
            let circle = ggBool(o, "circle", true)
            let usesCircle = o.values["circle"] == nil ? true : circle
            if usesCircle {
                let c2 = try ggMakeContext(width, height)
                ggFillTop(c2, ggChromeColor(bgStr), x: 0, yTop: 0, w: W, h: H, canvasH: H)
                c2.saveGState()
                let r = min(W, H) / 2
                let rect = ggRectBottom(W / 2 - r, H / 2 - r, r * 2, r * 2, H)
                c2.addPath(CGPath(ellipseIn: rect, transform: nil))
                c2.clip()
                ggDrawImageTop(c2, img, x: 0, yTop: 0, w: W, h: H, canvasH: H)
                c2.restoreGState()
                if let masked = c2.makeImage() { img = masked }
            }
        }
        let name = ggStr(o, "filename", "\(preset.id).png")
        var out = try ggImageOutput(slug: slug, image: img, name: name, metadata: ["platform": .string(preset.id)], notice: preset.hint)
        out.preview = PreviewPayload(kind: .image, data: out.preview?.data, mime: "image/png", width: width, height: height, caption: preset.label)
        return out
    }
}

// MARK: - Package factory

public enum GraphicsGeneratorsPackage {
    public static func engines() -> [String: any ToolEngine] {
        var all: [String: any ToolEngine] = [:]
        for s in ["background-generator", "css-noise-generator", "css-pattern-generator", "gradient-generator", "mesh-gradient-generator", "noise-texture-generator", "pattern-generator"] {
            all[s] = GGBGEngine(slug: s)
        }
        all["barcode-generator"] = GGBarcodeEngine(slug: "barcode-generator", defaultSymbology: "code128", defaultValue: "HELLO-123")
        all["ean-barcode"] = GGBarcodeEngine(slug: "ean-barcode", defaultSymbology: "ean13", defaultValue: "400638133393")
        all["upc-barcode"] = GGBarcodeEngine(slug: "upc-barcode", defaultSymbology: "upca", defaultValue: "03600029145")
        for s in ["browser-mockup", "laptop-mockup", "macos-window-frame", "phone-mockup", "windows-window-frame"] {
            all[s] = GGBrowserMockupEngine(slug: s)
        }
        all["palette-generator"] = GGPaletteEngine()
        for s in ["border-radius", "css-blob-generator", "css-button-generator", "css-shadow", "glassmorphism-generator", "neo-brutalism-generator", "neumorphism-generator", "responsive-font-calculator", "spacing-calculator", "text-shadow-generator", "type-scale"] {
            all[s] = GGCSSShadowEngine(slug: s)
        }
        all["text-favicon"] = GGTextFaviconEngine()
        all["font-inspector"] = GGFontInspectorEngine()
        all["font-pairing"] = GGFontPairingEngine()
        all["gif-maker"] = GGGifMakerEngine()
        all["color-blindness-simulator"] = GGColorBlindnessEngine()
        all["image-optimizer"] = GGImageOptimizerEngine()
        all["add-text-to-image"] = GGAddTextEngine()
        all["add-caption"] = GGMemeEngine(slug: "add-caption")
        all["meme-generator"] = GGMemeEngine(slug: "meme-generator")
        all["photo-editor"] = GGPhotoEditorEngine()
        all["placeholder-image"] = GGPlaceholderEngine()
        all["aspect-ratio"] = GGAspectRatioEngine()
        all["dpi-calculator"] = GGDPIEngine()
        all["qr-generator"] = GGQRGeneratorEngine()
        all["vcard-qr"] = GGVCardQREngine()
        all["wifi-qr"] = GGWifiQREngine()
        all["screenshot-studio"] = GGScreenshotStudioEngine()
        for s in ["instagram-post-image", "instagram-story-image", "linkedin-banner-image", "linkedin-post-image", "profile-picture-maker", "social-image-maker", "social-image-resizer", "x-header-image", "x-post-image", "youtube-banner-image", "youtube-thumbnail-image"] {
            all[s] = GGSocialEngine(slug: s)
        }
        return all
    }
}
