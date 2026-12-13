import Foundation

// MARK: - Color (web images/design color helpers)

struct DcRGB { var r: Double, g: Double, b: Double }
struct DcHSL { var h: Double, s: Double, l: Double }

func dcClamp01(_ v: Double) -> Double { Swift.min(1, Swift.max(0, v)) }

func dcHexToRGB(_ hex: String) -> DcRGB? {
    var raw = hex.trimmingCharacters(in: .whitespaces)
    if raw.hasPrefix("#") { raw.removeFirst() }
    if raw.count == 3 {
        raw = raw.map { "\($0)\($0)" }.joined()
    } else if raw.count == 8 {
        raw = String(raw.prefix(6))
    }
    guard raw.count == 6, raw.allSatisfy({ $0.isHexDigit }) else { return nil }
    func part(_ i: Int) -> Double {
        let idx = raw.index(raw.startIndex, offsetBy: i)
        return Double(UInt8(raw[idx..<raw.index(idx, offsetBy: 2)], radix: 16) ?? 0)
    }
    return DcRGB(r: part(0), g: part(2), b: part(4))
}

func dcRGBToHex(_ c: DcRGB) -> String {
    func part(_ v: Double) -> String {
        let n = Int(dcRound(Swift.min(255, Swift.max(0, v))))
        return String(format: "%02x", n)
    }
    return "#\(part(c.r))\(part(c.g))\(part(c.b))"
}

func dcHSLToRGB(_ hsl: DcHSL) -> DcRGB {
    let hn = ((hsl.h.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 360
    let sn = dcClamp01(hsl.s / 100), ln = dcClamp01(hsl.l / 100)
    if sn == 0 {
        let v = dcRound(ln * 255)
        return DcRGB(r: v, g: v, b: v)
    }
    let q = ln < 0.5 ? ln * (1 + sn) : ln + sn - ln * sn
    let p = 2 * ln - q
    func hue(_ t: Double) -> Double {
        var tt = t
        if tt < 0 { tt += 1 }
        if tt > 1 { tt -= 1 }
        if tt < 1.0 / 6 { return p + (q - p) * 6 * tt }
        if tt < 1.0 / 2 { return q }
        if tt < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - tt) * 6 }
        return p
    }
    return DcRGB(r: dcRound(hue(hn + 1.0 / 3) * 255),
                 g: dcRound(hue(hn) * 255),
                 b: dcRound(hue(hn - 1.0 / 3) * 255))
}

func dcRGBToHSL(_ c: DcRGB) -> DcHSL {
    let rn = c.r / 255, gn = c.g / 255, bn = c.b / 255
    let maxV = Swift.max(rn, gn, bn), minV = Swift.min(rn, gn, bn)
    let l = (maxV + minV) / 2
    var h = 0.0, s = 0.0
    let d = maxV - minV
    if d != 0 {
        s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        if maxV == rn { h = ((gn - bn) / d + (gn < bn ? 6 : 0)) * 60 }
        else if maxV == gn { h = ((bn - rn) / d + 2) * 60 }
        else { h = ((rn - gn) / d + 4) * 60 }
    }
    return DcHSL(h: dcRound(h * 100) / 100, s: s * 100, l: l * 100)
}

func dcParseColor(_ input: String, fallback: String = "#000000") -> DcRGB {
    let text = input.trimmingCharacters(in: .whitespaces)
    if let hex = dcHexToRGB(text) { return hex }
    // rgb(r, g, b) / rgba(...)
    if let re = try? NSRegularExpression(pattern: "^rgba?\\(\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)", options: [.caseInsensitive]),
       let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
        func num(_ i: Int) -> Double {
            guard let r = Range(m.range(at: i), in: text) else { return 0 }
            return Double(text[r]) ?? 0
        }
        return DcRGB(r: Swift.min(255, Swift.max(0, num(1))),
                     g: Swift.min(255, Swift.max(0, num(2))),
                     b: Swift.min(255, Swift.max(0, num(3))))
    }
    if let re = try? NSRegularExpression(pattern: "^hsla?\\(\\s*([\\d.]+)\\s*[, ]\\s*([\\d.]+)%?\\s*[, ]\\s*([\\d.]+)%?", options: [.caseInsensitive]),
       let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
        func num(_ i: Int) -> Double {
            guard let r = Range(m.range(at: i), in: text) else { return 0 }
            return Double(text[r]) ?? 0
        }
        return dcHSLToRGB(DcHSL(h: num(1), s: num(2), l: num(3)))
    }
    let names: [String: String] = [
        "black": "#000000", "white": "#ffffff", "red": "#ff0000", "green": "#008000",
        "blue": "#0000ff", "yellow": "#ffff00", "cyan": "#00ffff", "magenta": "#ff00ff",
        "gray": "#808080", "grey": "#808080", "orange": "#ffa500", "purple": "#800080",
        "transparent": "#000000",
    ]
    if let named = names[text.lowercased()], let rgb = dcHexToRGB(named) { return rgb }
    return dcHexToRGB(fallback) ?? DcRGB(r: 0, g: 0, b: 0)
}

func dcLuminance(_ c: DcRGB) -> Double {
    func lin(_ v: Double) -> Double {
        let x = v / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
}

func dcContrastRatio(_ a: DcRGB, _ b: DcRGB) -> Double {
    let l1 = dcLuminance(a), l2 = dcLuminance(b)
    return (Swift.max(l1, l2) + 0.05) / (Swift.min(l1, l2) + 0.05)
}

func dcRGBToHSV(_ c: DcRGB) -> (h: Double, s: Double, v: Double) {
    let rn = c.r / 255, gn = c.g / 255, bn = c.b / 255
    let maxV = Swift.max(rn, gn, bn), minV = Swift.min(rn, gn, bn)
    let delta = maxV - minV
    var h = 0.0
    if delta != 0 {
        if maxV == rn { h = 60 * ((gn - bn) / delta).truncatingRemainder(dividingBy: 6) }
        else if maxV == gn { h = 60 * ((bn - rn) / delta + 2) }
        else { h = 60 * ((rn - gn) / delta + 4) }
    }
    if h < 0 { h += 360 }
    return (dcRound(h * 100) / 100, maxV == 0 ? 0 : (delta / maxV) * 100, maxV * 100)
}

func dcSRGBToLinear(_ v: Double) -> Double {
    let c = v / 255
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
}

func dcRGBToOKLCH(_ c: DcRGB) -> (l: Double, c: Double, h: Double) {
    let r = dcSRGBToLinear(c.r), g = dcSRGBToLinear(c.g), b = dcSRGBToLinear(c.b)
    func cbrt(_ v: Double) -> Double { v >= 0 ? pow(v, 1.0 / 3) : -pow(-v, 1.0 / 3) }
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s
    let a = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
    let bb = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
    let chroma = (a * a + bb * bb).squareRoot()
    var h = atan2(bb, a) * 180 / Double.pi
    if h < 0 { h += 360 }
    return (dcRound(L * 10000) / 100, dcRound(chroma * 10000) / 10000, dcRound(h * 100) / 100)
}

func dcOKLCHCSS(l: Double, c: Double, h: Double) -> String {
    "oklch(\(dcFixed(l / 100, 3)) \(dcFixed(c, 4)) \(Int(dcRound(h)))deg)"
}

func dcWCAG(_ fg: String, _ bg: String) -> (ratio: Double, aaNormal: Bool, aaLarge: Bool,
                                            aaaNormal: Bool, aaaLarge: Bool, nonText: Bool) {
    let ratio = dcContrastRatio(dcParseColor(fg), dcParseColor(bg))
    return (dcRound(ratio * 100) / 100, ratio >= 4.5, ratio >= 3, ratio >= 7, ratio >= 4.5, ratio >= 3)
}

func dcAccessibleForeground(_ background: String) -> String {
    let bg = dcParseColor(background)
    let candidates = ["#ffffff", "#111111", "#000000", "#f8fafc", "#0b1120"]
    return candidates.max(by: { dcContrastRatio(dcParseColor($0), bg) < dcContrastRatio(dcParseColor($1), bg) }) ?? "#ffffff"
}

func dcColorTools(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    var base = (input.text ?? "").trimmingCharacters(in: .whitespaces)
    if base.isEmpty { base = dcOptStr(input, "color", "#3366cc") }
    if base.isEmpty { base = "#3366cc" }
    let rgb = dcParseColor(base, fallback: "#3366cc")
    let hsl = dcRGBToHSL(rgb)
    let hsv = dcRGBToHSV(rgb)
    let oklch = dcRGBToOKLCH(rgb)
    let hex = dcRGBToHex(rgb)
    let on = dcAccessibleForeground(base)
    let ratio = dcWCAG(on, base)
    let lines = [
        "Input: \(base)",
        "HEX: \(hex)",
        "RGB: rgb(\(Int(dcRound(rgb.r))), \(Int(dcRound(rgb.g))), \(Int(dcRound(rgb.b))))",
        "HSL: hsl(\(Int(dcRound(hsl.h))), \(Int(dcRound(hsl.s)))%, \(Int(dcRound(hsl.l)))%)",
        "HSV: hsv(\(Int(dcRound(hsv.h))), \(Int(dcRound(hsv.s)))%, \(Int(dcRound(hsv.v)))%)",
        "OKLCH: \(dcOKLCHCSS(l: oklch.l, c: oklch.c, h: oklch.h))",
        "CSS: --color: \(hex);",
        "",
        "Accessible text on \(hex): \(on) (\(dcJSNum(ratio.ratio)):1)",
    ]
    return dcTextOutput(lines.joined(separator: "\n"), metadata: [
        "hex": .string(hex), "contrast": .number(ratio.ratio),
    ])
}

func dcContrast(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    var foreground = dcOptStr(input, "foreground", "")
    if foreground.isEmpty {
        foreground = dcOptStr(input, "color", "")
    }
    if foreground.isEmpty {
        foreground = (input.text ?? "").trimmingCharacters(in: .whitespaces)
    }
    if foreground.isEmpty { foreground = "#111827" }
    let backgroundOpt = input.options.values["background"]?.stringValue
    let background = (backgroundOpt?.isEmpty == false) ? backgroundOpt! : "#ffffff"
    let result = dcWCAG(foreground, background)
    let suggested = dcAccessibleForeground(background)
    let lines = [
        "Foreground: \(dcRGBToHex(dcParseColor(foreground)))",
        "Background: \(dcRGBToHex(dcParseColor(background)))",
        "Contrast ratio: \(dcJSNum(result.ratio)):1",
        "AA normal text (4.5:1): \(result.aaNormal ? "PASS" : "FAIL")",
        "AA large text (3:1): \(result.aaLarge ? "PASS" : "FAIL")",
        "AAA normal text (7:1): \(result.aaaNormal ? "PASS" : "FAIL")",
        "AAA large text (4.5:1): \(result.aaaLarge ? "PASS" : "FAIL")",
        "Non-text UI (3:1): \(result.nonText ? "PASS" : "FAIL")",
        "Suggested accessible foreground: \(suggested) (\(dcJSNum(dcWCAG(suggested, background).ratio)):1)",
    ]
    return dcTextOutput(lines.joined(separator: "\n"), metadata: [
        "ratio": .number(result.ratio), "aaNormal": .bool(result.aaNormal),
        "aaLarge": .bool(result.aaLarge), "aaaNormal": .bool(result.aaaNormal),
        "aaaLarge": .bool(result.aaaLarge), "nonText": .bool(result.nonText),
    ])
}

// MARK: - px-to-rem family

func dcFluidClamp(_ slug: String, minPx: Double, maxPx: Double, minVw: Double, maxVw: Double,
                  rootPx: Double) throws -> (clamp: String, calc: String, minPx: Double,
                                             maxPx: Double, minVw: Double, maxVw: Double) {
    let minV = dcClampNum(minPx, fallback: 14, min: 1, max: 500)
    let maxV = dcClampNum(maxPx, fallback: 32, min: 1, max: 500)
    let minVp = dcClampNum(minVw, fallback: 360, min: 100, max: 10000)
    let maxVp = dcClampNum(maxVw, fallback: 1200, min: 101, max: 10000)
    if maxVp <= minVp {
        throw dcInvalid(slug, "The maximum viewport must be wider than the minimum viewport.")
    }
    if maxV <= minV {
        throw dcInvalid(slug, "The maximum size must be larger than the minimum size.")
    }
    let slope = (maxV - minV) / (maxVp - minVp)
    let intercept = minV - slope * minVp
    func toUnit(_ px: Double) -> String { "\(dcFixed(px / rootPx, 4))rem" }
    let calc = "calc(\(dcFixed(slope, 5)) * 100vw + \(toUnit(intercept)))"
    let clampStr = "clamp(\(toUnit(minV)), \(calc), \(toUnit(maxV)))"
    return (clampStr, calc, minV, maxV, minVp, maxVp)
}

func dcPxTool(_ input: ToolInput, mode: String) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    func opt(_ key: String, _ fallback: Double, _ lo: Double = -1e6, _ hi: Double = 1e6) -> Double {
        guard input.options.values[key] != nil else { return dcClampNum(fallback, fallback: fallback, min: lo, max: hi) }
        return dcClampNum(input.options.double(key, default: fallback), fallback: fallback, min: lo, max: hi)
    }
    let root = opt("root", 16, 1, 100)
    var lines: [String] = []
    var meta: [String: MetadataValue] = ["mode": .string(mode)]
    switch mode {
    case "px-to-rem":
        let px = opt("value", input.options.values["value"] != nil ? 24 : 24, -10000, 10000)
        let pxVal = input.options.values["value"] != nil ? px : opt("px", 24, -10000, 10000)
        lines = [
            "\(dcJSNum(pxVal))px = \(dcFixed(pxVal / root, 4))rem",
            "\(dcJSNum(pxVal))px = \(dcFixed(pxVal / 16, 4))rem at 16px root",
            "1rem = \(dcJSNum(root))px",
        ]
        meta["px"] = .number(pxVal)
        meta["rem"] = .number(dcRound((pxVal / root) * 10000) / 10000)
    case "clamp-generator":
        let fluid = try dcFluidClamp(input.slug,
                                     minPx: opt("minPx", 16), maxPx: opt("maxPx", 36),
                                     minVw: opt("minVw", 360), maxVw: opt("maxVw", 1200), rootPx: root)
        lines = [
            "clamp: \(fluid.clamp)",
            "calc: \(fluid.calc)",
            "Range: \(dcJSNum(fluid.minPx))px at \(dcJSNum(fluid.minVw))px -> \(dcJSNum(fluid.maxPx))px at \(dcJSNum(fluid.maxVw))px",
        ]
        meta["clamp"] = .string(fluid.clamp)
    case "viewport-calculator":
        let vw = opt("vw", 50, 0, 1000)
        let viewport = opt("viewportWidth", 1440, 1, 10000)
        let px = opt("px", 720, 0, 100000)
        let vh = opt("vh", 50, 0, 1000)
        let vheight = opt("viewportHeight", 900, 1, 10000)
        lines = [
            "\(dcJSNum(vw))vw at \(dcJSNum(viewport))px viewport = \(dcFixed((vw / 100) * viewport, 2))px",
            "\(dcJSNum(px))px = \(dcFixed((px / viewport) * 100, 3))vw at \(dcJSNum(viewport))px viewport",
            "vh: \(dcJSNum(vh))vh at \(dcJSNum(vheight))px = \(dcFixed((vh / 100) * vheight, 2))px",
        ]
        meta["pixels"] = .number(dcRound((vw / 100) * viewport * 100) / 100)
    case "grid-calculator":
        let grid = opt("grid", 8, 1, 200)
        let value = opt("value", 30, -10000, 10000)
        let snapped = dcRound(value / grid) * grid
        var scaleLines: [String] = []
        for i in 1...8 {
            scaleLines.append("\(i): \(dcFixed(grid * Double(i) / root, 3))px")
        }
        lines = [
            "\(dcJSNum(value))px snapped to a \(dcJSNum(grid))px grid = \(dcJSNum(snapped))px",
            "Nearest below: \(dcJSNum(floor(value / grid) * grid))px",
            "Nearest above: \(dcJSNum(ceil(value / grid) * grid))px",
            "",
            "Scale:",
        ] + scaleLines
        meta["snapped"] = .number(snapped)
    case "golden-ratio":
        let phi = (1 + Foundation.sqrt(5)) / 2
        let total = opt("value", 1000, 1, 100000)
        let large = total / phi, small = total - large
        let base = opt("base", 16)
        var scaleLines: [String] = []
        for step in 0...5 {
            scaleLines.append("step \(step): \(dcFixed(base * pow(phi, Double(step)), 2))px")
        }
        lines = [
            "φ = \(dcFixed(phi, 6))",
            "\(dcJSNum(total)) split by φ: large \(dcFixed(large, 2)), small \(dcFixed(small, 2))",
            "Ratio large/small = \(dcFixed(large / small, 6))",
            "",
            "Golden type scale:",
        ] + scaleLines
        meta["phi"] = .number(dcRound(phi * 1e6) / 1e6)
        meta["large"] = .number(dcRound(large * 100) / 100)
    default:
        lines = []
    }
    return dcTextOutput(lines.joined(separator: "\n"), metadata: meta)
}

// MARK: - IPv4 / subnet family

func dcParseIPv4(_ value: String) -> [Int]? {
    let parts = value.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    var nums: [Int] = []
    for p in parts {
        // JS Number(part): empty -> 0, spaces trimmed by Number; we require
        // plain decimal digits (with optional surrounding whitespace).
        let t = String(p).trimmingCharacters(in: .whitespaces)
        if t.isEmpty { nums.append(0); continue }
        guard let n = Double(t), n == n.rounded(), n >= 0, n <= 255 else { return nil }
        nums.append(Int(n))
    }
    return nums
}

func dcIPToInt(_ ip: [Int]) -> UInt32 {
    (UInt32(ip[0]) << 24) | (UInt32(ip[1]) << 16) | (UInt32(ip[2]) << 8) | UInt32(ip[3])
}

func dcIntToIP(_ value: UInt32) -> String {
    "\((value >> 24) & 255).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)"
}

func dcMaskFor(_ prefix: Int) -> UInt32 {
    prefix == 0 ? 0 : (0xFFFF_FFFF << (32 - prefix))
}

func dcCIDROf(start: UInt32, end: UInt32) -> String {
    for prefix in stride(from: 32, through: 0, by: -1) {
        let mask = dcMaskFor(prefix)
        let base = start & mask
        if base == start && (base | ~mask) >= end {
            return "\(dcIntToIP(base))/\(prefix)"
        }
    }
    return "0.0.0.0/0"
}

func dcSubnet(_ input: ToolInput) async throws -> ToolOutput {
    let raw = try dcRequiredText(input).trimmingCharacters(in: .whitespaces)
    let parts = raw.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    let ipText = parts.first ?? ""
    let prefixText = parts.count > 1 ? parts[1] : ""
    guard let ipParts = dcParseIPv4(ipText), let prefix = Int(prefixText),
          prefixText.trimmingCharacters(in: .whitespaces) == String(prefix) || Int(prefixText) != nil,
          prefix >= 0 && prefix <= 32 else {
        throw dcInvalid(input.slug, "Enter an IPv4 CIDR such as 192.168.1.10/24.")
    }
    let mask = dcMaskFor(prefix)
    let base = dcIPToInt(ipParts) & mask
    let broadcast = base | ~mask
    let first = prefix == 32 ? base : base &+ 1
    let last = prefix == 31 ? broadcast : broadcast &- 1
    let hostCount = prefix >= 31 ? 0.0 : pow(2.0, Double(32 - prefix)) - 2
    let lines = [
        "address: \(ipText)",
        "prefix: \(prefix)",
        "netmask: \(dcIntToIP(mask))",
        "network: \(dcIntToIP(base))/\(prefix)",
        "broadcast: \(dcIntToIP(broadcast))",
        "firstHost: \(prefix < 31 ? dcIntToIP(first) : "none")",
        "lastHost: \(prefix < 31 ? dcIntToIP(last) : "none")",
        "hostCount: \(dcJSNum(hostCount))",
    ]
    return dcTextOutput(lines.joined(separator: "\n"))
}

func dcCidrSplitter(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let raw = try dcRequiredText(input).trimmingCharacters(in: .whitespaces)
    let parts = raw.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    let ipText = parts.first ?? ""
    let prefixText = parts.count > 1 ? parts[1] : ""
    let prefix = Int(prefixText) ?? -1
    let newPrefix: Int
    if input.options.values["newPrefix"] != nil {
        newPrefix = input.options.int("newPrefix", default: prefix + 1)
    } else {
        newPrefix = prefix + 1
    }
    guard let ipParts = dcParseIPv4(ipText), prefix >= 0 && prefix <= 32 else {
        throw dcInvalid(input.slug, "Enter an IPv4 CIDR such as 10.0.0.0/16.")
    }
    guard newPrefix > prefix && newPrefix <= 32 else {
        throw dcInvalid(input.slug, "The new prefix must be larger than the original and at most 32.")
    }
    let count = pow(2.0, Double(newPrefix - prefix))
    if count > 4096 {
        throw dcInvalid(input.slug, "Too many subnets (limit 4096).")
    }
    let base = dcIPToInt(ipParts) & dcMaskFor(prefix)
    let step = UInt32(pow(2.0, Double(32 - newPrefix)))
    var subnets: [String] = []
    for i in 0..<Int(count) {
        try await dcTick(progress, i, Int(count), "Splitting")
        subnets.append("\(dcIntToIP(base + UInt32(i) * step))/\(newPrefix)")
    }
    return dcTextOutput(subnets.joined(separator: "\n"),
                        metadata: ["subnets": .number(Double(subnets.count))])
}

func dcIPRange(_ input: ToolInput, _ progress: ProgressSink) async throws -> ToolOutput {
    let raw = try dcRequiredText(input).trimmingCharacters(in: .whitespaces)
    // Split on /\s*[-–]\s*/ keeping at most the first two pieces.
    var pieces: [String] = []
    var current = ""
    var idx = raw.startIndex
    while idx < raw.endIndex {
        let c = raw[idx]
        if c == "-" || c == "–" {
            // Consume surrounding whitespace run around the dash.
            pieces.append(current.trimmingCharacters(in: .whitespaces))
            current = ""
            idx = raw.index(after: idx)
            while idx < raw.endIndex && raw[idx].isWhitespace { idx = raw.index(after: idx) }
            continue
        }
        current.append(c)
        idx = raw.index(after: idx)
    }
    pieces.append(current.trimmingCharacters(in: .whitespaces))
    let startText = pieces.first ?? ""
    let endText = pieces.count > 1 ? pieces[1] : ""
    guard let startIP = dcParseIPv4(startText), let endIP = dcParseIPv4(endText) else {
        throw dcInvalid(input.slug, "Enter a range such as 192.168.0.1 - 192.168.0.20.")
    }
    let start = dcIPToInt(startIP), end = dcIPToInt(endIP)
    if start > end {
        throw dcInvalid(input.slug, "The start address must not be greater than the end address.")
    }
    var blocks: [String] = []
    var cursor = UInt64(start)
    let end64 = UInt64(end)
    while cursor <= end64 {
        var block = dcCIDROf(start: UInt32(cursor), end: end)
        let unadjustedParts = block.split(separator: "/").map(String.init)
        var prefix = Int(unadjustedParts[1]) ?? 32
        var size = UInt64(1) << UInt64(32 - prefix)
        if cursor + size - 1 > end64 {
            while prefix < 32 && cursor + (UInt64(1) << UInt64(32 - prefix)) - 1 > end64 {
                prefix += 1
            }
            block = "\(dcIntToIP(UInt32(cursor) & dcMaskFor(prefix)))/\(prefix)"
            size = UInt64(1) << UInt64(32 - prefix)
        }
        blocks.append(block)
        // Web advances from the unadjusted cidrOf() address plus the
        // adjusted block size; kept faithful even where that is quirky.
        cursor = UInt64(dcParseIPv4(unadjustedParts[0]).map(dcIPToInt) ?? 0) + size
        try await dcTick(progress, blocks.count, 256, "Converting")
        if blocks.count > 256 {
            throw dcInvalid(input.slug, "Too many CIDR blocks (limit 256).")
        }
    }
    return dcTextOutput(blocks.joined(separator: "\n"),
                        metadata: ["blocks": .number(Double(blocks.count))])
}

func dcExpandIPv6(_ slug: String, _ value: String) throws -> (groups: [String], prefix: Int?) {
    let trimmed = value.trimmingCharacters(in: .whitespaces)
    let splitParts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    let address = splitParts.first ?? ""
    let prefixText = splitParts.count > 1 ? splitParts[1] : nil
    if address.isEmpty {
        throw dcInvalid(slug, "IPv6 address is empty.")
    }
    var halves = address.components(separatedBy: "::")
    if halves.count > 2 {
        throw dcInvalid(slug, "Invalid IPv6 address: multiple '::' groups.")
    }
    if halves.count == 1 && address.contains("::") { halves = ["", ""] }
    let left = (halves.first?.isEmpty == false) ? halves[0].split(separator: ":", omittingEmptySubsequences: false).map(String.init) : []
    let right = (halves.count == 2 && !halves[1].isEmpty) ? halves[1].split(separator: ":", omittingEmptySubsequences: false).map(String.init) : []
    let missing = 8 - left.count - right.count
    if halves.count == 1 && left.count != 8 {
        throw dcInvalid(slug, "Invalid IPv6 address: expected 8 groups.")
    }
    if halves.count == 2 && missing < 0 {
        throw dcInvalid(slug, "Invalid IPv6 address: too many groups.")
    }
    var groupsRaw = left + Array(repeating: "0", count: Swift.max(0, missing)) + right
    groupsRaw = groupsRaw.map { g -> String in
        guard (1...4).contains(g.count), g.allSatisfy({ $0.isHexDigit }),
              let v = UInt32(g, radix: 16) else {
            // Thrown below via sentinel handling; rethrow properly:
            return "\u{1}INVALID:\(g)"
        }
        return String(v, radix: 16)
    }
    for (i, g) in groupsRaw.enumerated() where g.hasPrefix("\u{1}INVALID:") {
        throw dcInvalid(slug, "Invalid IPv6 group \"\(String(g.dropFirst(9)))\".")
        _ = i
    }
    var prefix: Int? = nil
    if let prefixText {
        prefix = Int(prefixText)
    }
    return (groupsRaw, prefix)
}

func dcCompressIPv6(_ groups: [String]) -> String {
    var bestStart = -1, bestLength = 0
    var i = 0
    while i < groups.count {
        if groups[i] != "0" { i += 1; continue }
        var j = i
        while j < groups.count && groups[j] == "0" { j += 1 }
        if j - i > bestLength { bestStart = i; bestLength = j - i }
        i = j
    }
    if bestLength < 2 { return groups.joined(separator: ":") }
    let left = groups[..<bestStart].joined(separator: ":")
    let right = groups[(bestStart + bestLength)...].joined(separator: ":")
    return "\(left)::\(right)"
}

func dcIPv6(_ input: ToolInput) async throws -> ToolOutput {
    let rawText = try dcRequiredText(input)
    let parts = try dcExpandIPv6(input.slug, rawText)
    if parts.groups.count != 8 {
        throw dcInvalid(input.slug, "IPv6 address must expand to eight groups.")
    }
    func stripZeros(_ g: String) -> String {
        var s = g
        while s.count > 1 && s.first == "0" { s.removeFirst() }
        return s
    }
    let expanded = parts.groups.map { String(repeating: "0", count: 4 - $0.count) + $0 }
        .joined(separator: ":")
    let compressed = dcCompressIPv6(parts.groups.map(stripZeros))
    let prefixString: String
    if let p = parts.prefix { prefixString = String(p) }
    else if rawText.contains("/") { prefixString = "NaN" }
    else { prefixString = "none" }
    let text = "Expanded: \(expanded)\nCompressed: \(compressed)\nPrefix: \(prefixString)"
    return dcTextOutput(text)
}

func dcIPConverter(_ input: ToolInput) async throws -> ToolOutput {
    let raw = try dcRequiredText(input).trimmingCharacters(in: .whitespaces)
    var ip: [Int]? = nil
    if !raw.isEmpty && raw.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
        // JS: >>> shifts truncate to 32 bits.
        let big = UInt64(raw) ?? 0
        let v = UInt32(truncatingIfNeeded: big)
        ip = [Int((v >> 24) & 255), Int((v >> 16) & 255), Int((v >> 8) & 255), Int(v & 255)]
    } else if raw.count == 8 && raw.allSatisfy({ $0.isHexDigit }) {
        ip = (0..<4).map { off in
            let idx = raw.index(raw.startIndex, offsetBy: off * 2)
            return Int(UInt8(raw[idx..<raw.index(idx, offsetBy: 2)], radix: 16) ?? 0)
        }
    } else {
        ip = dcParseIPv4(raw)
    }
    guard let ip else {
        throw dcInvalid(input.slug, "Enter an IPv4 address, a 32-bit integer, or 8 hex digits.")
    }
    let value = dcIPToInt(ip)
    func hexStr(_ v: UInt32) -> String { String(v, radix: 16) }
    let mapped = "::ffff:\(hexStr(UInt32(ip[0])))\(String(format: "%02x", ip[1])):\(hexStr(UInt32(ip[2])))\(String(format: "%02x", ip[3]))"
    let lines = [
        "address: \(ip.map(String.init).joined(separator: "."))",
        "integer: \(value)",
        "hex: 0x\(String(format: "%08x", value))",
        "binary: \(ip.map { String(format: "%08b", $0) }.joined(separator: "."))",
        "mappedIPv6: \(mapped)",
    ]
    return dcTextOutput(lines.joined(separator: "\n"))
}

func dcChmod(_ input: ToolInput) async throws -> ToolOutput {
    try dcCheckLimit(input.slug, input.text)
    var octal: Int
    let raw = (input.text ?? "").trimmingCharacters(in: .whitespaces)
    if !raw.isEmpty && (3...4).contains(raw.count) && raw.allSatisfy({ $0 >= "0" && $0 <= "7" }) {
        octal = Int(String(raw.suffix(3)), radix: 8) ?? 0
    } else {
        func bit(_ key: String) -> Int { dcOptBool(input, key, false) ? 1 : 0 }
        let bits = [
            bit("ownerRead") * 4 + bit("ownerWrite") * 2 + bit("ownerExecute"),
            bit("groupRead") * 4 + bit("groupWrite") * 2 + bit("groupExecute"),
            bit("otherRead") * 4 + bit("otherWrite") * 2 + bit("otherExecute"),
        ]
        octal = bits[0] * 64 + bits[1] * 8 + bits[2]
    }
    func digitSym(_ d: Int) -> String {
        "\(d & 4 != 0 ? "r" : "-")\(d & 2 != 0 ? "w" : "-")\(d & 1 != 0 ? "x" : "-")"
    }
    let octStr = String(format: "%03o", octal)
    let symbolic = octStr.map { digitSym(Int(String($0)) ?? 0) }.joined()
    let umask = String(format: "%03o", 0o777 & ~octal)
    let text = "Octal: 0\(octStr)\nSymbolic: -\(symbolic)\nUmask for this mode: \(umask)"
    return dcTextOutput(text)
}
