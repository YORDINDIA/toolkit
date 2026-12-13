import Foundation

// MARK: - Errors

public enum GFXEffectsPixelError: Error, Sendable, Equatable {
    case message(String)
    case cancelled
}

// MARK: - Options

public struct GFXEffectsOptions: Sendable {
    public var amount: Double?
    public var levels: Double?
    public var threshold: Double?
    public var radius: Double?
    public var size: Double?
    public var angle: Double?
    public var color: String?
    public var shadow: String?
    public var highlight: String?
    public var gamma: Double?
    public var hue: Double?
    public var type: String?
    public var monochrome: Bool = true
    public var strength: Double?
    /// Deterministic grain/vintage source when set (tests). Web exposes no seed.
    public var seed: UInt64?

    public init() {}
}

// MARK: - Colour helpers (port of src/features/images/helpers/color.ts)

public struct GFXEffectsRGB: Sendable, Equatable {
    public var r: Double
    public var g: Double
    public var b: Double
    public init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
}

public struct GFXEffectsHSL: Sendable {
    public var h: Double
    public var s: Double
    public var l: Double
    public init(h: Double, s: Double, l: Double) { self.h = h; self.s = s; self.l = l }
}

public enum GFXEffectsColor {
    public static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v))
    }

    public static func hexToRgb(_ hex: String) -> GFXEffectsRGB? {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        if raw.count == 3 {
            raw = raw.map { String(repeating: String($0), count: 2) }.joined()
        }
        if raw.count == 8 {
            raw = String(raw.prefix(6))
        }
        guard raw.count == 6, raw.allSatisfy({ $0.isHexDigit }) else { return nil }
        func part(_ offset: Int) -> Double {
            let s = raw.index(raw.startIndex, offsetBy: offset)
            let e = raw.index(s, offsetBy: 2)
            return Double(UInt8(raw[s..<e], radix: 16) ?? 0)
        }
        return GFXEffectsRGB(r: part(0), g: part(2), b: part(4))
    }

    private static func regexMatch(_ text: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, range: range), m.numberOfRanges > 1 else { return nil }
        var out: [String] = []
        for i in 1..<m.numberOfRanges {
            let r = m.range(at: i)
            if r.location == NSNotFound { out.append("") } else {
                out.append(String(text[Range(r, in: text)!]))
            }
        }
        return out
    }

    public static func parseColor(_ input: String?, fallback: String = "#000000") -> GFXEffectsRGB {
        let text = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let hex = hexToRgb(text) { return hex }
        if let m = regexMatch(text, "^rgba?\\(\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)") {
            return GFXEffectsRGB(
                r: clamp(Double(m[0]) ?? 0, 0, 255),
                g: clamp(Double(m[1]) ?? 0, 0, 255),
                b: clamp(Double(m[2]) ?? 0, 0, 255))
        }
        if let m = regexMatch(text, "^hsla?\\(\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)%?\\s*[, ]\\s*([\\d.]+)%?") {
            return hslToRgb(GFXEffectsHSL(
                h: Double(m[0]) ?? 0, s: Double(m[1]) ?? 0, l: Double(m[2]) ?? 0))
        }
        let names: [String: String] = [
            "black": "#000000", "white": "#ffffff", "red": "#ff0000", "green": "#008000",
            "blue": "#0000ff", "yellow": "#ffff00", "cyan": "#00ffff", "magenta": "#ff00ff",
            "gray": "#808080", "grey": "#808080", "orange": "#ffa500", "purple": "#800080",
            "transparent": "#000000",
        ]
        if let named = hexToRgb(names[text.lowercased()] ?? "") { return named }
        return hexToRgb(fallback) ?? GFXEffectsRGB(r: 0, g: 0, b: 0)
    }

    /// JS Math.round: half up (toward +infinity on .5).
    public static func jsRound(_ v: Double) -> Double {
        (v + 0.5).rounded(.down)
    }

    public static func rgbToHsl(_ rgb: GFXEffectsRGB) -> GFXEffectsHSL {
        let rn = rgb.r / 255, gn = rgb.g / 255, bn = rgb.b / 255
        let max = max(rn, gn, bn), min = min(rn, gn, bn)
        let l = (max + min) / 2
        var h = 0.0, s = 0.0
        let d = max - min
        if d != 0 {
            s = l > 0.5 ? d / (2 - max - min) : d / (max + min)
            if max == rn {
                h = ((gn - bn) / d + (gn < bn ? 6 : 0)) * 60
            } else if max == gn {
                h = ((bn - rn) / d + 2) * 60
            } else {
                h = ((rn - gn) / d + 4) * 60
            }
        }
        return GFXEffectsHSL(h: jsRound(h * 100) / 100, s: s * 100, l: l * 100)
    }

    public static func hslToRgb(_ hsl: GFXEffectsHSL) -> GFXEffectsRGB {
        let hn = ((hsl.h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)) / 360
        let sn = clamp(hsl.s / 100, 0, 1), ln = clamp(hsl.l / 100, 0, 1)
        if sn == 0 {
            let v = jsRound(ln * 255)
            return GFXEffectsRGB(r: v, g: v, b: v)
        }
        let q = ln < 0.5 ? ln * (1 + sn) : ln + sn - ln * sn
        let p = 2 * ln - q
        func hue(_ t: Double) -> Double {
            var tt = t
            if tt < 0 { tt += 1 }
            if tt > 1 { tt -= 1 }
            if tt < 1.0 / 6.0 { return p + (q - p) * 6 * tt }
            if tt < 1.0 / 2.0 { return q }
            if tt < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - tt) * 6 }
            return p
        }
        return GFXEffectsRGB(
            r: jsRound(hue(hn + 1.0 / 3.0) * 255),
            g: jsRound(hue(hn) * 255),
            b: jsRound(hue(hn - 1.0 / 3.0) * 255))
    }

    public static func rgbToHex(_ rgb: GFXEffectsRGB) -> String {
        func part(_ v: Double) -> String {
            let s = String(format: "%02x", Int(jsRound(clamp(v, 0, 255))))
            return s
        }
        return "#\(part(rgb.r))\(part(rgb.g))\(part(rgb.b))"
    }
}

// MARK: - Pixel operations (port of helpers/effects.ts)

public enum GFXEffectsPixelOps {
    public static let effectNames: [String] = [
        "grayscale", "sepia", "invert", "duotone", "posterize", "threshold", "emboss",
        "edges", "sketch", "halftone", "pixelate", "colorize", "vignette", "grain",
        "blur", "sharpen", "gamma", "hue", "solarize", "colorblind",
        "noir", "warm", "matte", "cool", "vintage", "faded",
    ]

    /// Uint8ClampedArray store: clamp 0...255, round half to even, NaN to 0.
    public static func clampByte(_ v: Double) -> UInt8 {
        if v.isNaN || v <= 0 { return 0 }
        if v >= 255 { return 255 }
        return UInt8(v.rounded(.toNearestOrEven))
    }

    public static func num(_ v: Double?, _ fallback: Double) -> Double {
        guard let v, v.isFinite else { return fallback }
        return v
    }

    public static func jsRound(_ v: Double) -> Double { GFXEffectsColor.jsRound(v) }

    public static func clampNum(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v))
    }

    static func luma(_ r: Double, _ g: Double, _ b: Double) -> Double {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func setGray(_ data: inout [UInt8], _ index: Int, _ value: Double) {
        let v = clampByte(value)
        data[index] = v
        data[index + 1] = v
        data[index + 2] = v
    }

    /// effectStrength from image-effects.ts: clamped intensity times look factor.
    public static func effectStrength(intensity: Double?, preset: String?) -> Double {
        let inten = clampNum(num(intensity, 100), 0, 100)
        let look: Double
        switch preset ?? "default" {
        case "subtle": look = 0.5
        case "strong": look = 1.5
        default: look = 1
        }
        return (inten / 100) * look
    }

    static func colorblindMatrix(_ type: String) -> [[Double]]? {
        let key = type.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
        switch key {
        case "protanopia", "protan":
            return [[0.567, 0.433, 0], [0.558, 0.442, 0], [0, 0.242, 0.758]]
        case "deuteranopia", "deuteran":
            return [[0.625, 0.375, 0], [0.7, 0.3, 0], [0, 0.3, 0.7]]
        case "tritanopia", "tritan":
            return [[0.95, 0.05, 0], [0, 0.433, 0.567], [0, 0.475, 0.525]]
        case "protanomaly":
            return [[0.817, 0.183, 0], [0.333, 0.667, 0], [0, 0.125, 0.875]]
        case "deuteranomaly":
            return [[0.8, 0.2, 0], [0.258, 0.742, 0], [0, 0.142, 0.858]]
        case "tritanomaly":
            return [[0.967, 0.033, 0], [0, 0.733, 0.267], [0, 0.183, 0.817]]
        case "achromatopsia", "achroma", "monochrome":
            return [[0.299, 0.587, 0.114], [0.299, 0.587, 0.114], [0.299, 0.587, 0.114]]
        default:
            return nil
        }
    }

    public static let colorBlindTypes: [String] = [
        "protanopia", "deuteranopia", "tritanopia", "protanomaly",
        "deuteranomaly", "tritanomaly", "achromatopsia",
    ]

    static func convolve(_ data: inout [UInt8], _ width: Int, _ height: Int,
                         _ kernel: [Double], divisor: Double = 1, bias: Double = 0,
                         isCancelled: @Sendable () -> Bool = { false }) throws {
        let source = data
        let side = Int(jsRound(kernel.count.doubleValue.squareRoot()))
        let half = side / 2
        for y in 0..<height {
            if y % 64 == 0, isCancelled() { throw GFXEffectsPixelError.cancelled }
            for x in 0..<width {
                var r = 0.0, g = 0.0, b = 0.0
                for ky in 0..<side {
                    for kx in 0..<side {
                        let px = min(width - 1, max(0, x + kx - half))
                        let py = min(height - 1, max(0, y + ky - half))
                        let weight = kernel[ky * side + kx]
                        let idx = (py * width + px) * 4
                        r += Double(source[idx]) * weight
                        g += Double(source[idx + 1]) * weight
                        b += Double(source[idx + 2]) * weight
                    }
                }
                let out = (y * width + x) * 4
                data[out] = clampByte(r / divisor + bias)
                data[out + 1] = clampByte(g / divisor + bias)
                data[out + 2] = clampByte(b / divisor + bias)
            }
        }
    }

    public static func boxBlur(_ data: inout [UInt8], _ width: Int, _ height: Int, _ radius: Double,
                               isCancelled: @Sendable () -> Bool = { false }) throws {
        let r = Int(clampNum(jsRound(radius), 0, 40))
        if r == 0 { return }
        let window = r * 2 + 1
        var src = data
        var dst = [UInt8](repeating: 0, count: data.count)
        // Horizontal pass (all four channels, as in web).
        for y in 0..<height {
            if y % 64 == 0, isCancelled() { throw GFXEffectsPixelError.cancelled }
            let row = y * width * 4
            for c in 0..<4 {
                var sum = 0
                for x in -r...r {
                    sum += Int(src[row + min(width - 1, max(0, x)) * 4 + c])
                }
                for x in 0..<width {
                    dst[row + x * 4 + c] = clampByte(Double(sum) / Double(window))
                    let outgoing = min(width - 1, max(0, x - r))
                    let incoming = min(width - 1, max(0, x + r + 1))
                    sum += Int(src[row + incoming * 4 + c]) - Int(src[row + outgoing * 4 + c])
                }
            }
        }
        // Vertical pass.
        src = dst
        dst = [UInt8](repeating: 0, count: data.count)
        for x in 0..<width {
            if x % 64 == 0, isCancelled() { throw GFXEffectsPixelError.cancelled }
            for c in 0..<4 {
                var sum = 0
                for y in -r...r {
                    sum += Int(src[min(height - 1, max(0, y)) * width * 4 + x * 4 + c])
                }
                for y in 0..<height {
                    dst[(y * width + x) * 4 + c] = clampByte(Double(sum) / Double(window))
                    let outgoing = min(height - 1, max(0, y - r))
                    let incoming = min(height - 1, max(0, y + r + 1))
                    sum += Int(src[incoming * width * 4 + x * 4 + c]) - Int(src[outgoing * width * 4 + x * 4 + c])
                }
            }
        }
        data = dst
    }

    /// Apply one named effect in place. RGBA buffer, row-major top-down.
    public static func apply(data: inout [UInt8], width: Int, height: Int,
                             effect: String, options: GFXEffectsOptions = GFXEffectsOptions(),
                             isCancelled: @Sendable () -> Bool = { false }) throws {
        func checkpoint() throws {
            if isCancelled() { throw GFXEffectsPixelError.cancelled }
        }
        try checkpoint()
        if let strength = options.strength, strength != 1 {
            let original = data
            var inner = options
            inner.strength = nil
            try apply(data: &data, width: width, height: height, effect: effect, options: inner, isCancelled: isCancelled)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                for c in 0..<3 {
                    data[i + c] = clampByte(Double(original[i + c]) + (Double(data[i + c]) - Double(original[i + c])) * strength)
                }
                i += 4
            }
            return
        }
        let amount = num(options.amount, 1)
        var rng: SplitMix64? = options.seed.map { SplitMix64(seed: $0) }
        func rand() -> Double {
            if var r = rng {
                let v = r.nextDouble()
                rng = r
                return v
            }
            return Double.random(in: 0..<1)
        }
        switch effect {
        case "grayscale", "noir":
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let gray = luma(Double(data[i]), Double(data[i + 1]), Double(data[i + 2]))
                setGray(&data, i, gray)
                i += 4
            }
            if effect == "noir" {
                i = 0
                while i < data.count {
                    if (i & 0x3FFFF) == 0 { try checkpoint() }
                    let v = Double(data[i])
                    let boosted = min(255, max(0, (v - 128) * 1.12 + 128))
                    data[i] = clampByte(boosted * 0.96)
                    data[i + 1] = clampByte(boosted * 0.98)
                    data[i + 2] = clampByte(boosted * 1.04)
                    i += 4
                }
            }
        case "sepia", "warm":
            let strength = effect == "warm" ? clampNum(amount * 0.45, 0, 1) : clampNum(amount, 0, 1)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let r = Double(data[i]), g = Double(data[i + 1]), b = Double(data[i + 2])
                let tr = min(255, 0.393 * r + 0.769 * g + 0.189 * b)
                let tg = min(255, 0.349 * r + 0.686 * g + 0.168 * b)
                let tb = min(255, 0.272 * r + 0.534 * g + 0.131 * b)
                data[i] = clampByte(r + (tr - r) * strength)
                data[i + 1] = clampByte(g + (tg - g) * strength)
                data[i + 2] = clampByte(b + (tb - b) * strength)
                i += 4
            }
        case "invert", "solarize":
            let cutoff = num(options.threshold, 128)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                for c in 0..<3 {
                    let value = data[i + c]
                    let active = effect == "invert" ? true : Double(value) >= cutoff
                    data[i + c] = active ? 255 - value : value
                }
                i += 4
            }
        case "duotone":
            let shadow = GFXEffectsColor.parseColor(options.shadow ?? "#101426")
            let highlight = GFXEffectsColor.parseColor(options.highlight ?? "#ffd27f")
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let t = luma(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) / 255
                data[i] = clampByte(shadow.r + (highlight.r - shadow.r) * t)
                data[i + 1] = clampByte(shadow.g + (highlight.g - shadow.g) * t)
                data[i + 2] = clampByte(shadow.b + (highlight.b - shadow.b) * t)
                i += 4
            }
        case "posterize":
            let levels = Int(clampNum(jsRound(num(options.levels, 4)), 2, 32))
            let step = 255.0 / Double(levels - 1)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                for c in 0..<3 {
                    data[i + c] = clampByte(jsRound(Double(data[i + c]) / step) * step)
                }
                i += 4
            }
        case "threshold":
            let cutoff = num(options.threshold, 128)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let v = luma(Double(data[i]), Double(data[i + 1]), Double(data[i + 2])) >= cutoff ? 255.0 : 0.0
                setGray(&data, i, v)
                i += 4
            }
        case "emboss":
            try convolve(&data, width, height, [-2, -1, 0, -1, 1, 1, 0, 1, 2], divisor: 1, bias: 128, isCancelled: isCancelled)
        case "sharpen":
            try convolve(&data, width, height, [0, -1, 0, -1, 5, -1, 0, -1, 0], divisor: 1, bias: 0, isCancelled: isCancelled)
        case "edges":
            let source = data
            func gray(_ x: Int, _ y: Int) -> Double {
                let idx = (min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))) * 4
                return luma(Double(source[idx]), Double(source[idx + 1]), Double(source[idx + 2]))
            }
            for y in 0..<height {
                if y % 128 == 0 { try checkpoint() }
                for x in 0..<width {
                    let gx = -gray(x - 1, y - 1) + gray(x + 1, y - 1)
                        - 2 * gray(x - 1, y) + 2 * gray(x + 1, y)
                        - gray(x - 1, y + 1) + gray(x + 1, y + 1)
                    let gy = -gray(x - 1, y - 1) - 2 * gray(x, y - 1) - gray(x + 1, y - 1)
                        + gray(x - 1, y + 1) + 2 * gray(x, y + 1) + gray(x + 1, y + 1)
                    setGray(&data, (y * width + x) * 4, hypot(gx, gy))
                }
            }
        case "sketch":
            var grayBuf = data
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let v = luma(Double(data[i]), Double(data[i + 1]), Double(data[i + 2]))
                setGray(&grayBuf, i, v)
                i += 4
            }
            try boxBlur(&grayBuf, width, height, max(1, jsRound(num(options.radius, 2))), isCancelled: isCancelled)
            i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let tone = Double(grayBuf[i])
                let inverted = 255 - tone
                let dodge = tone == 255 ? 255.0 : min(255, (inverted * 255) / (255 - tone))
                setGray(&data, i, dodge)
                i += 4
            }
        case "halftone":
            let cell = Int(clampNum(jsRound(num(options.size, 8)), 2, 64))
            let angle = num(options.angle, 15) * Double.pi / 180
            let cosA = cos(angle), sinA = sin(angle)
            let cellD = Double(cell)
            for y in 0..<height {
                if y % 128 == 0 { try checkpoint() }
                for x in 0..<width {
                    let cx = floor(Double(x) / cellD) * cellD + cellD / 2
                    let cy = floor(Double(y) / cellD) * cellD + cellD / 2
                    let dx = Double(x) - cx, dy = Double(y) - cy
                    let rx = dx * cosA + dy * sinA, ry = -dx * sinA + dy * cosA
                    // Web keeps a `- ry * 0` term; sx is cx + rx.
                    let sx = Int(jsRound(cx + rx)), sy = Int(jsRound(cy + ry))
                    let idx = (min(height - 1, max(0, sy)) * width + min(width - 1, max(0, sx))) * 4
                    // Reads live data, matching web in-place mutation.
                    let lum = luma(Double(data[idx]), Double(data[idx + 1]), Double(data[idx + 2])) / 255
                    let radius = (1 - lum) * cellD * 0.72
                    let inside = hypot(rx, ry) <= radius
                    setGray(&data, (y * width + x) * 4, inside ? 0 : 255)
                }
            }
        case "pixelate":
            let block = Int(clampNum(jsRound(num(options.size, 10)), 2, 128))
            var by = 0
            while by < height {
                var bx = 0
                while bx < width {
                    var r = 0.0, g = 0.0, b = 0.0, count = 0
                    for y in by..<min(height, by + block) {
                        for x in bx..<min(width, bx + block) {
                            let idx = (y * width + x) * 4
                            r += Double(data[idx]); g += Double(data[idx + 1]); b += Double(data[idx + 2]); count += 1
                        }
                    }
                    if count > 0 {
                        r /= Double(count); g /= Double(count); b /= Double(count)
                        for y in by..<min(height, by + block) {
                            for x in bx..<min(width, bx + block) {
                                let idx = (y * width + x) * 4
                                data[idx] = clampByte(r); data[idx + 1] = clampByte(g); data[idx + 2] = clampByte(b)
                            }
                        }
                    }
                    bx += block
                }
                by += block
            }
        case "colorize", "cool", "matte", "vintage", "faded":
            let tint: GFXEffectsRGB
            switch effect {
            case "colorize": tint = GFXEffectsColor.parseColor(options.color ?? "#3366cc")
            case "cool": tint = GFXEffectsRGB(r: 120, g: 170, b: 255)
            case "matte": tint = GFXEffectsRGB(r: 226, g: 214, b: 192)
            case "vintage": tint = GFXEffectsRGB(r: 208, g: 170, b: 110)
            default: tint = GFXEffectsRGB(r: 222, g: 222, b: 216)
            }
            let strength = effect == "colorize" ? clampNum(amount, 0, 1) : 0.25
            let mixed = tint.r * 0.3 + tint.g * 0.59 + tint.b * 0.11
            let scale = mixed == 0 ? 1.0 : 255 / max(1, mixed)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let gray = luma(Double(data[i]), Double(data[i + 1]), Double(data[i + 2]))
                let r0 = Double(data[i]), g0 = Double(data[i + 1]), b0 = Double(data[i + 2])
                data[i] = clampByte(r0 * (1 - strength) + gray * (tint.r / 255) * scale * strength)
                data[i + 1] = clampByte(g0 * (1 - strength) + gray * (tint.g / 255) * scale * strength)
                data[i + 2] = clampByte(b0 * (1 - strength) + gray * (tint.b / 255) * scale * strength)
                if effect == "matte" || effect == "faded" {
                    data[i] = clampByte(Double(data[i]) * 0.85 + 32)
                    data[i + 1] = clampByte(Double(data[i + 1]) * 0.85 + 32)
                    data[i + 2] = clampByte(Double(data[i + 2]) * 0.85 + 32)
                }
                i += 4
            }
            if effect == "vintage" {
                i = 0
                while i < data.count {
                    if (i & 0x3FFFF) == 0 { try checkpoint() }
                    let noise = (rand() - 0.5) * 18
                    data[i] = clampByte(Double(data[i]) + noise)
                    data[i + 1] = clampByte(Double(data[i + 1]) + noise)
                    data[i + 2] = clampByte(Double(data[i + 2]) + noise)
                    i += 4
                }
            }
        case "vignette":
            let strength = clampNum(num(options.amount, 0.6), 0, 1)
            let cx = Double(width) / 2, cy = Double(height) / 2
            let maxDist = hypot(cx, cy)
            for y in 0..<height {
                if y % 128 == 0 { try checkpoint() }
                for x in 0..<width {
                    let d = hypot(Double(x) - cx, Double(y) - cy) / maxDist
                    let falloff = clampNum((d - 0.35) / 0.65, 0, 1)
                    let factor = 1 - strength * falloff * falloff
                    let idx = (y * width + x) * 4
                    data[idx] = clampByte(Double(data[idx]) * factor)
                    data[idx + 1] = clampByte(Double(data[idx + 1]) * factor)
                    data[idx + 2] = clampByte(Double(data[idx + 2]) * factor)
                }
            }
        case "grain":
            let strength = clampNum(num(options.amount, 18), 0, 100)
            let mono = options.monochrome
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let base = (rand() - 0.5) * strength
                data[i] = clampByte(Double(data[i]) + base)
                data[i + 1] = clampByte(Double(data[i + 1]) + (mono ? base : (rand() - 0.5) * strength))
                data[i + 2] = clampByte(Double(data[i + 2]) + (mono ? base : (rand() - 0.5) * strength))
                i += 4
            }
        case "blur":
            try boxBlur(&data, width, height, num(options.radius, 3), isCancelled: isCancelled)
        case "gamma":
            let gamma = clampNum(num(options.gamma, 1.2), 0.1, 5)
            let exponent = 1 / gamma
            var table = [UInt8](repeating: 0, count: 256)
            for v in 0..<256 {
                table[v] = clampByte(255 * pow(Double(v) / 255, exponent))
            }
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                data[i] = table[Int(data[i])]
                data[i + 1] = table[Int(data[i + 1])]
                data[i + 2] = table[Int(data[i + 2])]
                i += 4
            }
        case "hue":
            let shift = num(options.hue, 60)
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let hsl = GFXEffectsColor.rgbToHsl(GFXEffectsRGB(r: Double(data[i]), g: Double(data[i + 1]), b: Double(data[i + 2])))
                let rgb = GFXEffectsColor.hslToRgb(GFXEffectsHSL(h: hsl.h + shift, s: hsl.s, l: hsl.l))
                data[i] = clampByte(rgb.r)
                data[i + 1] = clampByte(rgb.g)
                data[i + 2] = clampByte(rgb.b)
                i += 4
            }
        case "colorblind":
            let typeName = options.type ?? "deuteranopia"
            guard let matrix = colorblindMatrix(typeName) else {
                throw GFXEffectsPixelError.message(
                    "Unknown colour-blindness type \"\(typeName)\". Use protanopia, deuteranopia, tritanopia or achromatopsia.")
            }
            var i = 0
            while i < data.count {
                if (i & 0x3FFFF) == 0 { try checkpoint() }
                let r = Double(data[i]), g = Double(data[i + 1]), b = Double(data[i + 2])
                data[i] = clampByte(matrix[0][0] * r + matrix[0][1] * g + matrix[0][2] * b)
                data[i + 1] = clampByte(matrix[1][0] * r + matrix[1][1] * g + matrix[1][2] * b)
                data[i + 2] = clampByte(matrix[2][0] * r + matrix[2][1] * g + matrix[2][2] * b)
                i += 4
            }
        default:
            throw GFXEffectsPixelError.message("Unknown effect \"\(effect)\".")
        }
    }
}

private extension Int {
    var doubleValue: Double { Double(self) }
}

/// Small deterministic generator used only when a seed is supplied.
public struct SplitMix64: Sendable {
    public var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func nextDouble() -> Double {
        // 53-bit mantissa like Math.random().
        Double(next() >> 11) / Double(1 << 53)
    }
}
