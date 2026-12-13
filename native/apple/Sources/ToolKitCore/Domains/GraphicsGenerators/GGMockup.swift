import Foundation
import CoreGraphics
import CoreImage
import ImageIO

// MARK: - Browser / device mockups (web helpers/geometry.ts mockupCanvas)

func ggMockupCanvas(source: CGImage, kind: String, o: OptionBag) throws -> CGImage {
    let pad = CGFloat(max(8, Int(ggRoundHalfUp(ggNum(o, "padding", 40, 8, 300)))))
    let isPhone = kind == "phone"
    let chrome = CGFloat(max(18, Int(ggRoundHalfUp(ggNum(o, "chrome", isPhone ? 54 : 44, 18, 200)))))
    let radius = CGFloat(ggNum(o, "radius", isPhone ? 36 : 12, 0, 200))
    let chromeColor = ggChromeColor(ggStr(o, "frameColor", "#202633"))
    let bgColor = ggChromeColor(ggStr(o, "background", "#e8e4da"))
    let sw = CGFloat(source.width), sh = CGFloat(source.height)
    var outerW, outerH: CGFloat
    if isPhone { outerW = sw + pad * 2; outerH = sh + chrome * 2 + pad * 2 }
    else if kind == "laptop" { outerW = sw + pad * 2 + 40; outerH = sh + chrome + pad * 2 + CGFloat(Int(ggRoundHalfUp(Double(sw) * 0.09))) }
    else { outerW = sw + pad * 2; outerH = sh + chrome + pad * 2 }
    let W = Int(outerW), H = Int(outerH)
    let ctx = try ggMakeContext(W, H)
    ggFillTop(ctx, bgColor, x: 0, yTop: 0, w: outerW, h: outerH, canvasH: CGFloat(H))
    let screenX = pad, screenY = pad + chrome

    func circle(_ cx: CGFloat, _ cyTop: CGFloat, _ r: CGFloat, _ color: CGColor) {
        ctx.setFillColor(color)
        let rect = ggRectBottom(cx - r, cyTop - r, r * 2, r * 2, CGFloat(H))
        ctx.fillEllipse(in: rect)
    }
    func text(_ s: String, x: CGFloat, cyTop: CGFloat, size: CGFloat = 12, color: CGColor, align: String = "left") {
        let font = ggFont(size: size, bold: false)
        let baseline = CGFloat(H) - cyTop - size * 0.35
        ggDrawLine(ctx, s, font: font, color: color, x: x, baselineY: baseline, align: align)
    }

    if kind == "laptop" {
        let lidW = sw + 24, lidH = sh + chrome + 18
        ggRoundedPathTop(ctx, x: pad - 12, yTop: pad - 12, w: lidW, h: lidH, r: 14, canvasH: CGFloat(H))
        ctx.setFillColor(ggChromeColor("#1d222c")); ctx.fillPath()
        ggFillTop(ctx, ggChromeColor("#ffffff"), x: screenX, yTop: screenY, w: sw, h: sh, canvasH: CGFloat(H))
        ggDrawImageTop(ctx, source, x: screenX, yTop: screenY, w: sw, h: sh, canvasH: CGFloat(H))
        let baseY = pad - 12 + lidH
        let basePath = CGMutablePath()
        basePath.move(to: CGPoint(x: pad - 40, y: CGFloat(H) - baseY))
        basePath.addLine(to: CGPoint(x: pad + lidW + 40, y: CGFloat(H) - baseY))
        basePath.addLine(to: CGPoint(x: pad + lidW + 64, y: CGFloat(H) - (baseY + CGFloat(Int(ggRoundHalfUp(Double(sw) * 0.075))))))
        basePath.addLine(to: CGPoint(x: pad - 64, y: CGFloat(H) - (baseY + CGFloat(Int(ggRoundHalfUp(Double(sw) * 0.075))))))
        basePath.closeSubpath()
        ctx.addPath(basePath); ctx.setFillColor(ggChromeColor("#c8cbd0")); ctx.fillPath()
        ggFillTop(ctx, ggChromeColor("#9aa1ab"), x: pad + lidW / 2 - 40, yTop: baseY + 4, w: 80, h: 8, canvasH: CGFloat(H))
        guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Mockup render failed.") }
        return img
    }

    let frameW = sw + (isPhone ? 24 : 0), frameH = sh + chrome + (isPhone ? 24 : 0)
    ggRoundedPathTop(ctx, x: pad, yTop: pad, w: frameW, h: frameH, r: radius, canvasH: CGFloat(H))
    ctx.setFillColor(chromeColor); ctx.fillPath()
    let innerX = screenX + (isPhone ? 12 : 0)

    if kind == "browser" || kind == "screenshot-studio" {
        ggFillTop(ctx, ggChromeColor("#eef0f3"), x: pad, yTop: pad, w: sw, h: chrome, canvasH: CGFloat(H))
        ["#ff5f57", "#febc2e", "#28c840"].enumerated().forEach { circle(pad + 18 + CGFloat($0.offset) * 20, pad + chrome / 2, 6, ggChromeColor($0.element)) }
        ggRoundedPathTop(ctx, x: pad + 78, yTop: pad + chrome / 2 - 10, w: max(60, sw - 100), h: 20, r: 6, canvasH: CGFloat(H))
        ctx.setFillColor(ggChromeColor("#ffffff")); ctx.fillPath()
        text("localhost", x: pad + 88, cyTop: pad + chrome / 2, color: ggChromeColor("#8a929c"))
    } else if kind == "macos" {
        ggFillTop(ctx, ggChromeColor("#32363d"), x: pad, yTop: pad, w: sw, h: chrome, canvasH: CGFloat(H))
        ["#ff5f57", "#febc2e", "#28c840"].enumerated().forEach { circle(pad + 20 + CGFloat($0.offset) * 22, pad + chrome / 2, 6, ggChromeColor($0.element)) }
        text("Screenshot", x: pad + sw / 2 - 30, cyTop: pad + chrome / 2, color: ggChromeColor("#b9bec7"))
    } else if kind == "windows" {
        ggFillTop(ctx, ggChromeColor("#f6f7f9"), x: pad, yTop: pad, w: sw, h: chrome, canvasH: CGFloat(H))
        text("Screenshot", x: pad + 14, cyTop: pad + chrome / 2, color: ggChromeColor("#2b3138"))
        ["─", "□", "×"].enumerated().forEach { text($0.element, x: pad + sw - 76 + CGFloat($0.offset) * 26, cyTop: pad + chrome / 2, color: ggChromeColor("#2b3138")) }
    } else if kind == "phone" {
        // speaker pill
        ctx.setFillColor(ggChromeColor("#0b0d10"))
        let pill = ggRectBottom(innerX + (sw + 24) / 2 - min(70, sw / 5), pad + 26 - 9, min(70, sw / 5) * 2, 18, CGFloat(H))
        ctx.fillEllipse(in: pill)
        ctx.setStrokeColor(ggChromeColor("#7d838d")); ctx.setLineWidth(2)
        circle(innerX + (sw + 24) / 2, screenY + sh + 18, 12, ggChromeColor("#202633"))
        // ring: redraw stroke circle outline
        ctx.setStrokeColor(ggChromeColor("#7d838d")); ctx.setLineWidth(2)
        let ring = ggRectBottom(innerX + (sw + 24) / 2 - 12, screenY + sh + 18 - 12, 24, 24, CGFloat(H))
        ctx.strokeEllipse(in: ring)
    }
    // clip image to rounded rect then draw
    ctx.saveGState()
    ggRoundedPathTop(ctx, x: innerX, yTop: screenY, w: sw, h: sh, r: isPhone ? 8 : 2, canvasH: CGFloat(H))
    ctx.clip()
    ggDrawImageTop(ctx, source, x: innerX, yTop: screenY, w: sw, h: sh, canvasH: CGFloat(H))
    ctx.restoreGState()
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Mockup render failed.") }
    return img
}
func ggChromeColor(_ s: String) -> CGColor { ggCGColorStr(s) }

struct GGBrowserMockupEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let frames: [String: String] = ["browser-mockup": "browser", "macos-window-frame": "macos", "windows-window-frame": "windows", "phone-mockup": "phone", "laptop-mockup": "laptop", "screenshot-studio": "screenshot-studio"]
        let requested = ggStr(o, "frame", slug)
        let kind = frames[requested] ?? frames[slug] ?? "browser"
        let file = try ggFirstFile(input, slug: slug)
        let source = try ggDecodeImage(file.data, slug: slug)
        let framed = try ggMockupCanvas(source: source, kind: kind, o: o)
        let base = (file.name as NSString).deletingPathExtension
        return try ggImageOutput(slug: slug, image: framed, name: "\(base)-\(kind).png", metadata: ["frame": .string(requested)])
    }
}

// MARK: - Frame canvas (screenshot-studio / photo frame) — port of frameCanvas geometry outer math

func ggFrameCanvas(source: CGImage, padding: Double, border: Double, borderColor: String, background: String, radius: Double, shadowBlur: Double, shadowOffsetY: Double = 0, slug: String) throws -> CGImage {
    let pad = Int(ggRoundHalfUp(padding)), bord = Int(ggRoundHalfUp(border)), shadow = Int(ggRoundHalfUp(shadowBlur))
    let oy = Int(ggRoundHalfUp(shadowOffsetY))
    let outer = pad + bord + shadow + abs(oy)
    let W = source.width + outer * 2
    let H = source.height + outer * 2 + abs(oy)
    let ctx = try ggMakeContext(W, H)
    ggFillTop(ctx, ggChromeColor(background), x: 0, yTop: 0, w: CGFloat(W), h: CGFloat(H), canvasH: CGFloat(H))
    let x = CGFloat(outer), y = CGFloat(outer + max(0, oy))
    let w = CGFloat(source.width + (pad + bord) * 2), h = CGFloat(source.height + (pad + bord) * 2)
    let r = CGFloat(max(0.0, min(Double(min(w, h) / 2), radius)))
    if shadow > 0 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: CGFloat(-oy)), blur: CGFloat(shadow), color: ggChromeColor("rgba(20,24,32,0.28)"))
        ggRoundedPathTop(ctx, x: x, yTop: y, w: w, h: h, r: r, canvasH: CGFloat(H))
        ctx.setFillColor(ggChromeColor(borderColor)); ctx.fillPath()
        ctx.restoreGState()
    } else {
        ggRoundedPathTop(ctx, x: x, yTop: y, w: w, h: h, r: r, canvasH: CGFloat(H))
        ctx.setFillColor(ggChromeColor(borderColor)); ctx.fillPath()
    }
    ctx.saveGState()
    ggRoundedPathTop(ctx, x: x + CGFloat(bord), yTop: y + CGFloat(bord), w: w - CGFloat(bord) * 2, h: h - CGFloat(bord) * 2, r: max(0, r - CGFloat(bord)), canvasH: CGFloat(H))
    ctx.clip()
    ggDrawImageTop(ctx, source, x: x + CGFloat(bord + pad), yTop: y + CGFloat(bord + pad), w: CGFloat(source.width), h: CGFloat(source.height), canvasH: CGFloat(H))
    ctx.restoreGState()
    guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Frame render failed.") }
    return img
}

struct GGScreenshotStudioEngine: ToolEngine {
    let slug = "screenshot-studio"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let file = try ggFirstFile(input, slug: slug)
        let source = try ggDecodeImage(file.data, slug: slug)
        var framed = try ggFrameCanvas(source: source, padding: ggNum(o, "padding", 28, 0, 300), border: ggNum(o, "border", 2, 0, 100), borderColor: ggStr(o, "borderColor", "#1b2430"), background: ggStr(o, "background", "#e9e5dc"), radius: ggNum(o, "radius", 14, 0, 300), shadowBlur: ggNum(o, "shadowBlur", 40, 0, 200), shadowOffsetY: ggNum(o, "shadowY", 18, -200, 200), slug: slug)
        let caption = ggStr(o, "text", ggStr(o, "caption", "")).trimmingCharacters(in: .whitespaces)
        if !caption.isEmpty {
            // Draw caption on a copy context (framed image as source)
            let ctx = try ggMakeContext(framed.width, framed.height)
            ggDrawImageTop(ctx, framed, x: 0, yTop: 0, w: CGFloat(framed.width), h: CGFloat(framed.height), canvasH: CGFloat(framed.height))
            ggDrawTextOverlay(ctx, canvasW: CGFloat(framed.width), canvasH: CGFloat(framed.height), text: caption,
                              position: ggStr(o, "position", "bottom"), fontSize: CGFloat(ggNum(o, "fontSize", 28, 6, 500)),
                              color: ggChromeColor(ggStr(o, "color", "#202733")), uppercase: false)
            if let img = ctx.makeImage() { framed = img }
        }
        let base = (file.name as NSString).deletingPathExtension
        return try ggImageOutput(slug: slug, image: framed, name: "\(base)-screenshot.png", metadata: ["caption": .string(caption)])
    }
}
