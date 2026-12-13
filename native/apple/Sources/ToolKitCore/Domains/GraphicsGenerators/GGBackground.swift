import Foundation
import CoreGraphics
import CoreImage
import ImageIO

// MARK: - Backgrounds (web: design/background-generator.ts + helpers/render.ts)

func ggBGColors(_ o: OptionBag, fallback: [String] = ["#ff8a5b", "#3b82f6", "#111827"]) -> [String] {
    ggColorsList(o, "colors", fallback: fallback)
}

func ggAddNoise(_ image: CGImage, intensity: Double, scale: Int = 1, monochrome: Bool = true, seed: Double = 12345) throws -> CGImage {
    let (bytes0, w, h) = try ggPixels(image)
    var bytes = bytes0
    var rnd = GGSeeded(seedRaw: seed)
    let strength = ggClamp(intensity, 0, 255)
    let sc = max(1, scale)
    var y = 0
    while y < h {
        var x = 0
        while x < w {
            let base = (rnd.next() - 0.5) * strength
            let rAdd = monochrome ? base : (rnd.next() - 0.5) * strength
            let gAdd = monochrome ? base : (rnd.next() - 0.5) * strength
            let bAdd = monochrome ? base : (rnd.next() - 0.5) * strength
            for dy in 0..<sc where y + dy < h {
                for dx in 0..<sc where x + dx < w {
                    let idx = ((y + dy) * w + (x + dx)) * 4
                    bytes[idx] = UInt8(ggClamp(Double(bytes[idx]) + rAdd, 0, 255))
                    bytes[idx + 1] = UInt8(ggClamp(Double(bytes[idx + 1]) + gAdd, 0, 255))
                    bytes[idx + 2] = UInt8(ggClamp(Double(bytes[idx + 2]) + bAdd, 0, 255))
                }
            }
            x += sc
        }
        y += sc
    }
    return try ggImageFromPixels(bytes, w: w, h: h)
}

func ggRenderBackground(mode: String, o: OptionBag, slug: String, width: Int, height: Int) throws -> CGImage {
    let palette = ggBGColors(o)
    let W = CGFloat(width), H = CGFloat(height)
    let ctx = try ggMakeContext(width, height)
    if mode == "gradient-generator" || mode == "linear" || mode == "wallpaper" {
        let angle = ggNum(o, "angle", 135, 0, 360) * Double.pi / 180
        // Web canvas coords (top-origin): start (x,y), end (W-x,H-y). Convert to CG bottom-origin by flipping y.
        let x = W / 2 - (cos(angle) * W) / 2
        let yTop = H / 2 - (sin(angle) * H) / 2
        let start = CGPoint(x: x, y: H - yTop)
        let end = CGPoint(x: W - x, y: H - (H - yTop))
        let colors = palette.map { ggCGColorStr($0) } as CFArray
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else {
            throw EngineError.ioFailure(message: "Could not create gradient.")
        }
        ctx.drawLinearGradient(grad, start: start, end: end, options: [])
        guard var img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Could not render background.") }
        if mode == "wallpaper" && ggBool(o, "noise", true) {
            img = try ggAddNoise(img, intensity: 8, scale: 1, monochrome: true, seed: 12345)
        }
        return img
    }
    if mode == "mesh-gradient-generator" || mode == "mesh" {
        ctx.setFillColor(ggCGColorStr(palette[0]))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        var rnd = GGSeeded(seedRaw: Double(palette.joined().count) + ggNum(o, "seed", 1, 0, 9999))
        let layers = Int(ggClamp(ggRoundHalfUp(ggNum(o, "layers", 5, 2, 16)), 2, 16))
        ctx.setBlendMode(.screen)
        for index in 0..<layers {
            let cx = CGFloat(rnd.next()) * W
            let cyTop = CGFloat(rnd.next()) * H
            let cy = H - cyTop
            let radius = max(W, H) * CGFloat(0.3 + rnd.next() * 0.5)
            let col = ggParseColor(palette[index % palette.count])
            let c1 = ggCGColor(col, alpha: 1)
            let c0 = ggCGColor(col, alpha: 0)
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c1, c0] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(grad, startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: radius, options: [])
            }
        }
        ctx.setBlendMode(.normal)
        guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Could not render background.") }
        return img
    }
    if mode == "noise-texture-generator" || mode == "noise" {
        // Fill mid-grey first (web starts transparent-black; native fills so noise is visible — noted in report).
        ctx.setFillColor(ggCGColorStr("#808080"))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Could not render background.") }
        return try ggAddNoise(img, intensity: ggNum(o, "intensity", 60, 0, 255), scale: Int(ggNum(o, "scale", 1, 1, 20)), monochrome: ggBool(o, "monochrome", true), seed: 12345)
    }
    if mode == "pattern-generator" || mode == "pattern" {
        let type = ggStr(o, "pattern", "dots")
        let a = palette[0], b = palette.count > 1 ? palette[1] : "#ffffff"
        let s = max(4.0, ggNum(o, "size", 48, 4, 500))
        ctx.setFillColor(ggCGColorStr(a))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(ggCGColorStr(b))
        ctx.setStrokeColor(ggCGColorStr(b))
        if type == "dots" {
            var yTop = s / 2
            while yTop < H {
                var x = s / 2
                while x < W {
                    let rect = ggRectBottom(x - s * 0.22, yTop - s * 0.22, s * 0.44, s * 0.44, H)
                    ctx.fillEllipse(in: rect)
                    x += s
                }
                yTop += s
            }
        } else if type == "grid" {
            ctx.setLineWidth(CGFloat(max(1.0, s / 24)))
            var yTop: CGFloat = 0
            while yTop < H {
                let y = H - yTop
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: W, y: y)); ctx.strokePath()
                yTop += s
            }
            var x: CGFloat = 0
            while x < W {
                ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: H)); ctx.strokePath()
                x += s
            }
        } else if type == "stripes" {
            ctx.setLineWidth(CGFloat(s / 2))
            var x: CGFloat = -H
            while x < W {
                ctx.move(to: CGPoint(x: x, y: H)); ctx.addLine(to: CGPoint(x: x + H, y: 0)); ctx.strokePath()
                x += s
            }
        } else if type == "checks" {
            var yTop: CGFloat = 0
            var row = 0
            while yTop < H {
                var x: CGFloat = 0
                var col = 0
                while x < W {
                    if col % 2 == row % 2 {
                        ggFillTop(ctx, ggCGColorStr(b), x: x, yTop: yTop, w: CGFloat(s), h: CGFloat(s), canvasH: H)
                    }
                    x += s; col += 1
                }
                yTop += s; row += 1
            }
        } else {
            throw ggInvalid(slug, "Unknown pattern \"\(type)\". Choose dots, grid, stripes or checks.")
        }
        guard let img = ctx.makeImage() else { throw EngineError.ioFailure(message: "Could not render background.") }
        return img
    }
    throw ggInvalid(slug, "Unknown background mode \"\(mode)\".")
}

struct GGBGEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let mode = o.values["mode"]?.stringValue ?? slug
        // Catalog preset mode may be absent when called directly: fall back to slug.
        let effectiveMode = o.values["mode"] == nil ? slug : mode
        let width = Int(ggClamp(ggRoundHalfUp(ggNum(o, "width", 1920, 1, 16384)), 1, 16384))
        let height = Int(ggClamp(ggRoundHalfUp(ggNum(o, "height", 1080, 1, 16384)), 1, 16384))
        let cssModes: Set<String> = ["css-pattern-generator", "gradient-generator", "css-noise-generator"]
        if cssModes.contains(effectiveMode) {
            let css: String
            do {
                if effectiveMode == "css-pattern-generator" {
                    let colors = ggColorsList(o, "colors", fallback: ["#1d2430", "#f6f3ec"])
                    css = try ggPatternCss(ggStr(o, "pattern", "dots"), colors, ggNum(o, "size", 24, 2, 500))
                } else if effectiveMode == "gradient-generator" {
                    let colors = ggColorsList(o, "colors", fallback: ["#ff8a5b", "#3b82f6"])
                    let gt = ggStr(o, "type", "linear")
                    let angle = ggNum(o, "angle", 135, 0, 360)
                    css = gt == "radial" ? "background: \(try ggRadialGradient(colors));" : gt == "conic" ? "background: \(try ggConicGradient(colors, angle));" : "background: \(try ggLinearGradient(colors, angle));"
                } else {
                    css = "background-image: url(\"data:image/svg+xml,\(ggEncodeURIComponent(ggNoiseSvg(o)))\");"
                }
            } catch let e as EngineError {
                throw EngineError.invalidInput(slug: slug, message: e.errorDescription ?? "Invalid gradient.")
            }
            return ggTextOutput(css, metadata: ["mode": .string(effectiveMode), "cssBytes": .number(Double(css.utf8.count))])
        }
        let renderMode = effectiveMode == "background-generator" ? ggStr(o, "style", "wallpaper") : effectiveMode
        let image = try ggRenderBackground(mode: renderMode, o: o, slug: slug, width: width, height: height)
        let cssType = renderMode == "mesh-gradient-generator" ? "mesh" : renderMode == "noise-texture-generator" ? "noise" : renderMode == "pattern-generator" ? "pattern" : "linear"
        let palette = ggBGColors(o)
        let css = (try? ggBackgroundCss(cssType, o, colors: palette)) ?? ""
        var out = try ggImageOutput(slug: slug, image: image, name: "background-\(width)x\(height).png", text: css, metadata: ["mode": .string(renderMode)])
        out.preview = PreviewPayload(kind: .image, data: out.preview?.data, mime: "image/png", width: width, height: height, caption: "\(width)×\(height)")
        return out
    }
}
