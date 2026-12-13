import Foundation

// Port of src/features/design/helpers/css.ts (byte-exact for tested paths).

func ggLinearGradient(_ colors: [String], _ angle: Double = 135) throws -> String {
    let list = colors.filter { !$0.isEmpty }
    if list.count < 2 { throw EngineError.invalidInput(slug: "", message: "Add at least two colours to a gradient.") }
    let stops = list.enumerated().map { "\( $0.element) \(Int(ggRoundHalfUp(Double($0.offset) / Double(list.count - 1) * 100)))%" }.joined(separator: ", ")
    return "linear-gradient(\(Int(ggRoundHalfUp(angle)))deg, \(stops))"
}
func ggRadialGradient(_ colors: [String]) throws -> String {
    let list = colors.filter { !$0.isEmpty }
    if list.count < 2 { throw EngineError.invalidInput(slug: "", message: "Add at least two colours to a gradient.") }
    let stops = list.enumerated().map { "\( $0.element) \(Int(ggRoundHalfUp(Double($0.offset) / Double(list.count - 1) * 100)))%" }.joined(separator: ", ")
    return "radial-gradient(circle at center, \(stops))"
}
func ggConicGradient(_ colors: [String], _ angle: Double = 0) throws -> String {
    let list = colors.filter { !$0.isEmpty }
    if list.count < 2 { throw EngineError.invalidInput(slug: "", message: "Add at least two colours to a gradient.") }
    let stops = list.enumerated().map { "\( $0.element) \(Int(ggRoundHalfUp(Double($0.offset) / Double(list.count) * 100)))%" }.joined(separator: ", ")
    return "conic-gradient(from \(Int(ggRoundHalfUp(angle)))deg, \(stops))"
}

struct GGShadowLayer { var x: Double?; var y: Double?; var blur: Double?; var spread: Double?; var color: String?; var inset: Bool = false }

func ggBoxShadow(_ layers: [GGShadowLayer]) -> String {
    if layers.isEmpty { return "none" }
    return layers.map { layer -> String in
        let parts = [layer.inset ? "inset" : "", "\(ggNumStr(layer.x ?? 0))px", "\(ggNumStr(layer.y ?? 8))px", "\(ggNumStr(layer.blur ?? 16))px", "\(ggNumStr(layer.spread ?? 0))px", layer.color ?? "rgba(16, 24, 40, 0.18)"]
        return parts.filter { !$0.isEmpty }.joined(separator: " ")
    }.joined(separator: ", ")
}
func ggTextShadow(_ layers: [GGShadowLayer]) -> String {
    if layers.isEmpty { return "none" }
    return layers.map { "\(ggNumStr($0.x ?? 2))px \(ggNumStr($0.y ?? 3))px \(ggNumStr($0.blur ?? 0))px \($0.color ?? "rgba(0,0,0,0.45)")" }.joined(separator: ", ")
}

func ggBorderRadius(tl: Double, tr: Double, br: Double, bl: Double, unit: String = "px") -> String {
    let a = ggClamp(tl, 0, 1e5), b = ggClamp(tr, 0, 1e5), c = ggClamp(br, 0, 1e5), d = ggClamp(bl, 0, 1e5)
    if a == b && b == c && c == d { return "\(ggNumStr(a))\(unit)" }
    return "\(ggNumStr(a))\(unit) \(ggNumStr(b))\(unit) \(ggNumStr(c))\(unit) \(ggNumStr(d))\(unit)"
}

func ggTypeScale(base: Double, ratio: Double, steps: Double) -> [(step: Int, px: Double, css: String)] {
    let count = Int(ggClamp(ggRoundHalfUp(steps), 1, 20))
    let value = ggClamp(ratio, 1.01, 3)
    let b = ggClamp(base, 1, 200)
    return (0..<count).map { index in
        let step = index - 2
        let px = b * pow(value, Double(step))
        return (step, ggRoundHalfUp(px * 100) / 100, "\(ggFixed(px / 16, 3))rem")
    }
}
func ggSpacingScale(base: Double, steps: Double) -> [String] {
    let count = Int(ggClamp(ggRoundHalfUp(steps), 1, 24))
    let b = ggClamp(base, 1, 100)
    return (0..<count).map { "\(ggFixed(b * Double($0 + 1) / 16, 3))rem" }
}

func ggFluidClamp(minPx: Double, maxPx: Double, minVw: Double, maxVw: Double, rootPx: Double = 16) throws -> (clamp: String, calc: String) {
    let mn = ggClamp(minPx, 1, 500), mx = ggClamp(maxPx, 1, 500)
    let minVp = ggClamp(minVw, 100, 10000), maxVp = ggClamp(maxVw, 101, 10000)
    if maxVp <= minVp { throw EngineError.invalidInput(slug: "", message: "The maximum viewport must be wider than the minimum viewport.") }
    if mx <= mn { throw EngineError.invalidInput(slug: "", message: "The maximum size must be larger than the minimum size.") }
    let slope = (mx - mn) / (maxVp - minVp)
    let intercept = mn - slope * minVp
    func toUnit(_ px: Double) -> String { "\(ggFixed(px / rootPx, 4))rem" }
    let calc = "calc(\(ggFixed(slope, 5)) * 100vw + \(toUnit(intercept)))"
    return ("clamp(\(toUnit(mn)), \(calc), \(toUnit(mx)))", calc)
}

func ggGlassCss(_ o: OptionBag) -> String {
    let blur = ggNum(o, "blur", 16, 0, 100)
    let opacity = ggNum(o, "opacity", 0.15, 0, 1)
    let radius = ggNum(o, "radius", 20, 0, 200)
    let border = ggStr(o, "borderColor", "rgba(255, 255, 255, 0.35)")
    let bg = ggHas(o, "background") && !ggStr(o, "background").isEmpty ? ggStr(o, "background") : "rgba(255, 255, 255, \(ggNumStr(opacity)))"
    // web: str(options.background, `rgba(255, 255, 255, ${opacity})`) — empty string stays empty in JS if passed; catalog default is "".
    // Catalog OptionBag in native tests may pass "" explicitly; replicate JS: if key present with "", bg="" unless fallback logic in surface.
    // To match web helper when background="" (catalog default), JS str returns "" -> "background: ;" which is degenerate; web surface likely omits.
    // Use computed default when empty (documented divergence only for empty explicit value).
    return [
        "background: \(bg);",
        "backdrop-filter: blur(\(ggNumStr(blur))px) saturate(160%);",
        "-webkit-backdrop-filter: blur(\(ggNumStr(blur))px) saturate(160%);",
        "border: 1px solid \(border);",
        "border-radius: \(ggNumStr(radius))px;",
        "box-shadow: 0 12px 40px rgba(15, 23, 42, 0.18);",
    ].joined(separator: "\n")
}
func ggNeoCss(_ o: OptionBag, mode: String) -> String {
    let bg = ggStr(o, "background", "#e8eef5")
    let size = ggNum(o, "size", 14, 1, 80)
    let radius = ggNum(o, "radius", 18, 0, 100)
    let light = "rgba(255,255,255,0.9)", dark = "rgba(163,177,198,0.65)"
    let s = ggNumStr(size), s2 = ggNumStr(size * 2)
    let shadows: [String: String] = [
        "flat": "\(s)px \(s)px \(s2)px \(dark), -\(s)px -\(s)px \(s2)px \(light)",
        "concave": "inset \(s)px \(s)px \(s2)px \(dark), inset -\(s)px -\(s)px \(s2)px \(light)",
        "convex": "\(s)px \(s)px \(s2)px \(dark), -\(s)px -\(s)px \(s2)px \(light), inset 2px 2px 4px rgba(255,255,255,0.6)",
        "pressed": "inset \(s)px \(s)px \(s2)px \(dark), inset -\(s)px -\(s)px \(s2)px \(light)",
    ]
    let shadow = shadows[mode] ?? shadows["flat"]!
    return "background: \(bg);\nborder-radius: \(ggNumStr(radius))px;\nbox-shadow: \(shadow);"
}
func ggNeoBrutalCss(_ o: OptionBag) -> String {
    let border = ggNum(o, "border", 3, 1, 20)
    let offset = ggNum(o, "offset", 6, 0, 40)
    let color = ggStr(o, "borderColor", "#111111")
    let bg = ggStr(o, "background", "#fffdf6")
    let shadow = ggStr(o, "shadowColor", "#111111")
    return "background: \(bg);\nborder: \(ggNumStr(border))px solid \(color);\nborder-radius: \(ggNumStr(ggNum(o, "radius", 0, 0, 50)))px;\nbox-shadow: \(ggNumStr(offset))px \(ggNumStr(offset))px 0 \(shadow);\ntransition: transform 120ms ease, box-shadow 120ms ease;"
}
func ggButtonCss(_ variant: String, _ o: OptionBag) -> String {
    let bg = ggStr(o, "background", "#155e75")
    let color = ggStr(o, "color", "#ffffff")
    let radius = ggNum(o, "radius", 10, 0, 100)
    let padding = "\(ggNumStr(ggNum(o, "paddingY", 12, 0, 100)))px \(ggNumStr(ggNum(o, "paddingX", 22, 0, 100)))px"
    let border = "\(ggNumStr(ggNum(o, "border", 1, 0, 20)))px solid \(ggStr(o, "borderColor", bg))"
    var base = "padding: \(padding);\nborder: \(border);\nborder-radius: \(ggNumStr(radius))px;\nfont: 600 15px/1.2 system-ui, sans-serif;\ncursor: pointer;"
    var hover = ""
    if variant == "outline" {
        base = base.replacingOccurrences(of: "background:", with: "") + "\nbackground: transparent;\ncolor: \(bg);"
        hover = "background: \(bg);\ncolor: #ffffff;"
    } else if variant == "soft" {
        base += "\nbackground: \(bg)22;\ncolor: \(bg);"
        hover = "background: \(bg)33;"
    } else if variant == "neo-brutal" {
        base += "\nbackground: \(bg);\ncolor: \(color);\nbox-shadow: 5px 5px 0 #111;"
        hover = "transform: translate(3px, 3px);\nbox-shadow: 2px 2px 0 #111;"
    } else {
        base += "\nbackground: \(bg);\ncolor: \(color);"
        hover = "filter: brightness(1.12);"
    }
    return "\(base)\n\n.button:hover {\n\(hover)\n}\n\n.button:focus-visible {\noutline: 3px solid \(bg)88;\noutline-offset: 3px;\n}"
}
func ggBlobCss(seed: Double, points: Double) -> String {
    var rnd = GGSeeded(seedRaw: seed)
    let n = Int(ggRoundHalfUp(points))
    let count = max(0, n)
    let values = (0..<count).map { _ in "\(ggFixed(30 + rnd.next() * 40, 1))%" }
    // web assumes >=8 values; pad with values[0] pattern like JS (undefined would print? JS values[7] ?? values[0])
    func v(_ i: Int) -> String { values.indices.contains(i) ? values[i] : (values.first ?? "30.0%") }
    let a = v(0), b = v(1), c = v(2), d = v(3), e = v(4), f = v(5), g = v(6), h = values.indices.contains(7) ? values[7] : a
    func numOf(_ s: String) -> Double { Double(s.dropLast()) ?? 0 }
    return "border-radius: \(a) \(ggNumStr(100 - numOf(a)))% \(b) \(ggNumStr(100 - numOf(b)))% / \(c) \(d) \(ggNumStr(100 - numOf(c)))% \(ggNumStr(100 - numOf(d)))%;\n/* organic variant */\nborder-radius: \(a) \(b) \(c) \(d) / \(e) \(f) \(g) \(h);"
}
func ggNoiseSvg(_ o: OptionBag) -> String {
    let frequency = ggNum(o, "frequency", 0.75, 0.01, 4)
    let octaves = Int(ggClamp(ggRoundHalfUp(ggNum(o, "octaves", 3, 1, 8)), 1, 8))
    let seed = Int(ggRoundHalfUp(ggNum(o, "seed", 1, 0, 9999)))
    let opacity = ggNum(o, "opacity", 0.35, 0, 1)
    let type = ggStr(o, "type", "fractalNoise")
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"200\" height=\"200\">\n  <filter id=\"n\">\n    <feTurbulence type=\"\(type)\" baseFrequency=\"\(ggNumStr(frequency))\" numOctaves=\"\(octaves)\" seed=\"\(seed)\" stitchTiles=\"stitch\"/>\n    <feColorMatrix type=\"saturate\" values=\"0\"/>\n  </filter>\n  <rect width=\"100%\" height=\"100%\" filter=\"url(#n)\" opacity=\"\(ggNumStr(opacity))\"/>\n</svg>"
}
func ggEncodeURIComponent(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-_.!~*'()")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
}
func ggPatternCss(_ type: String, _ colors: [String], _ size: Double = 24) throws -> String {
    let list = colors.filter { !$0.isEmpty }
    if list.isEmpty { throw EngineError.invalidInput(slug: "", message: "Add at least one colour to the pattern.") }
    let a = list[0], b = list.count > 1 ? list[1] : "transparent"
    let s = ggClamp(size, 2, 500)
    let ss = ggNumStr(s)
    switch type {
    case "dots":
        return "background-color: \(a);\nbackground-image: radial-gradient(\(b) 22%, transparent 23%);\nbackground-size: \(ss)px \(ss)px;"
    case "grid":
        return "background-color: \(a);\nbackground-image: linear-gradient(\(b) 1px, transparent 1px), linear-gradient(90deg, \(b) 1px, transparent 1px);\nbackground-size: \(ss)px \(ss)px;"
    case "stripes":
        return "background: repeating-linear-gradient(45deg, \(a) 0 \(ggNumStr(s / 2))px, \(b) \(ggNumStr(s / 2))px \(ss)px);"
    case "checks":
        let h = ggNumStr(s / 2)
        return "background-color: \(a);\nbackground-image: linear-gradient(45deg, \(b) 25%, transparent 25%), linear-gradient(-45deg, \(b) 25%, transparent 25%), linear-gradient(45deg, transparent 75%, \(b) 75%), linear-gradient(-45deg, transparent 75%, \(b) 75%);\nbackground-size: \(ss)px \(ss)px;\nbackground-position: 0 0, 0 \(h)px, \(h)px -\(h)px, -\(h)px 0;"
    case "waves":
        return "background: radial-gradient(circle at 100% 50%, transparent 20%, \(a) 21%, \(a) 34%, transparent 35%, transparent), radial-gradient(circle at 0% 50%, transparent 20%, \(b) 21%, \(b) 34%, transparent 35%, transparent) \(ggNumStr(s / 2))px \(ggNumStr(s / 2))px;\nbackground-color: \(a);\nbackground-size: \(ss)px \(ss)px;"
    default:
        throw EngineError.invalidInput(slug: "", message: "Unknown pattern \"\(type)\". Choose dots, grid, stripes, checks or waves.")
    }
}
func ggMeshGradientCss(_ colors: [String], _ layers: Double = 4) throws -> String {
    let list = colors.filter { !$0.isEmpty }
    if list.count < 2 { throw EngineError.invalidInput(slug: "", message: "Add at least two colours to the mesh gradient.") }
    var rnd = GGSeeded(seedRaw: Double(list.joined().count) + layers)
    let n = Int(ggClamp(ggRoundHalfUp(layers), 2, 12))
    let grads = (0..<n).map { index in
        let x = Int(ggRoundHalfUp(rnd.next() * 100)), y = Int(ggRoundHalfUp(rnd.next() * 100))
        return "radial-gradient(at \(x)% \(y)%, \(list[index % list.count]) 0%, transparent 60%)"
    }
    return "background-color: \(list[0]);\nbackground-image: \(grads.joined(separator: ", "));"
}
func ggBackgroundCss(_ type: String, _ o: OptionBag, colors: [String]) throws -> String {
    switch type {
    case "mesh": return try ggMeshGradientCss(colors, ggNum(o, "layers", 4))
    case "linear": return "background: \(try ggLinearGradient(colors, ggNum(o, "angle", 135)));"
    case "radial": return "background: \(try ggRadialGradient(colors));"
    case "conic": return "background: \(try ggConicGradient(colors, ggNum(o, "angle", 0)));"
    case "pattern": return try ggPatternCss(ggStr(o, "pattern", "dots"), colors, ggNum(o, "size", 24))
    case "noise":
        let svg = ggNoiseSvg(o)
        return "background-image: url(\"data:image/svg+xml,\(ggEncodeURIComponent(svg))\");\nbackground-color: \(colors.first ?? "#ff8a5b");"
    default:
        throw EngineError.invalidInput(slug: "", message: "Unknown background type \"\(type)\".")
    }
}

// Palette (design/helpers/color.ts harmonyPalette + shadeScale)
let ggHarmonies = ["complementary", "analogous", "triadic", "tetradic", "split-complementary", "monochromatic"]
func ggHarmonyPalette(_ hex: String, _ harmony: String, _ count: Int = 5) -> [String] {
    let hsl = ggRGBToHSL(ggParseColor(hex, fallback: "#3366cc"))
    let offsets: [String: [Double]] = [
        "complementary": [0, 180], "analogous": [-30, -15, 0, 15, 30], "triadic": [0, 120, 240],
        "tetradic": [0, 90, 180, 270], "split-complementary": [0, 150, 210], "monochromatic": [0, 0, 0, 0, 0],
    ]
    let hueOffsets = offsets[harmony] ?? offsets["analogous"]!
    var colors: [String] = []
    for index in 0..<max(1, min(12, count)) {
        let offset = hueOffsets[index % hueOffsets.count]
        let lightness = harmony == "monochromatic" ? ggClamp(15 + Double(index) * (70 / Double(max(1, count - 1))), 5, 95) : ggClamp(hsl.l + (index >= hueOffsets.count ? -12 : 0), 8, 92)
        let saturation = harmony == "monochromatic" ? hsl.s : ggClamp(hsl.s + (index >= hueOffsets.count ? 6 : 0), 4, 100)
        colors.append(ggRGBHex(ggHSLToRGB(h: hsl.h + offset, s: saturation, l: lightness)))
    }
    return colors
}
func ggShadeScale(_ hex: String, _ steps: Int = 10) -> [(step: Int, hex: String, hsl: String, oklch: String)] {
    let rgb = ggParseColor(hex, fallback: "#3366cc")
    let count = max(2, min(20, steps))
    return (0..<count).map { index in
        let mixWith: GGRGB = Double(index) < Double(count) / 2 ? GGRGB(r: 0, g: 0, b: 0) : GGRGB(r: 255, g: 255, b: 255)
        let half = Double(count) / 2
        let denom1 = (half - 1) == 0 ? 1.0 : half - 1
        let denom2raw = Double(count) - half - 1
        let denom2 = denom2raw == 0 ? 1.0 : denom2raw
        let t = Double(index) < half ? 1 - Double(index) / denom1 : (Double(index) - half + 1) / denom2
        // JS: (index-count/2+1)/(count-count/2-1||1) — for even count denominator = count/2-1
        let mixed = GGRGB(r: rgb.r + (mixWith.r - rgb.r) * t, g: rgb.g + (mixWith.g - rgb.g) * t, b: rgb.b + (mixWith.b - rgb.b) * t)
        let l = ggRGBToOKLCH(mixed)
        let hsl = ggRGBToHSL(mixed)
        return ((index + 1) * 100, ggRGBHex(mixed), "\(Int(ggRoundHalfUp(hsl.h))) \(Int(ggRoundHalfUp(hsl.s)))% \(Int(ggRoundHalfUp(hsl.l)))%", ggOKLCHCss(l))
    }
}

// Colour-blindness matrices
let ggCBTypes = ["protanopia", "deuteranopia", "tritanopia", "protanomaly", "deuteranomaly", "tritanomaly", "achromatopsia"]
func ggCBMatrix(_ type: String) -> [[Double]] {
    let m: [String: [[Double]]] = [
        "protanopia": [[0.567, 0.433, 0], [0.558, 0.442, 0], [0, 0.242, 0.758]],
        "deuteranopia": [[0.625, 0.375, 0], [0.7, 0.3, 0], [0, 0.3, 0.7]],
        "tritanopia": [[0.95, 0.05, 0], [0, 0.433, 0.567], [0, 0.475, 0.525]],
        "protanomaly": [[0.817, 0.183, 0], [0.333, 0.667, 0], [0, 0.125, 0.875]],
        "deuteranomaly": [[0.8, 0.2, 0], [0.258, 0.742, 0], [0, 0.142, 0.858]],
        "tritanomaly": [[0.967, 0.033, 0], [0, 0.733, 0.267], [0, 0.183, 0.817]],
        "achromatopsia": [[0.299, 0.587, 0.114], [0.299, 0.587, 0.114], [0.299, 0.587, 0.114]],
    ]
    return m[type.lowercased()] ?? m["deuteranopia"]!
}
func ggSimulateColor(_ input: String, _ type: String = "deuteranopia") -> GGRGB {
    let matrix = ggCBMatrix(type)
    let rgb = ggParseColor(input)
    let ch = [rgb.r, rgb.g, rgb.b]
    return GGRGB(r: ggClamp(ggRoundHalfUp(matrix[0][0] * ch[0] + matrix[0][1] * ch[1] + matrix[0][2] * ch[2]), 0, 255),
                 g: ggClamp(ggRoundHalfUp(matrix[1][0] * ch[0] + matrix[1][1] * ch[1] + matrix[1][2] * ch[2]), 0, 255),
                 b: ggClamp(ggRoundHalfUp(matrix[2][0] * ch[0] + matrix[2][1] * ch[1] + matrix[2][2] * ch[2]), 0, 255))
}
