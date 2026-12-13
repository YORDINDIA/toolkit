import Foundation

// MARK: - CSS shadow family (web: design/css-shadow.ts)

let ggFontPairs: [(heading: String, body: String, mood: String, css: String)] = [
    ("Fraunces, Georgia, serif", "DM Sans, system-ui, sans-serif", "Warm editorial", "--font-heading: 'Fraunces', Georgia, serif;\n--font-body: 'DM Sans', system-ui, sans-serif;"),
    ("Inter, system-ui, sans-serif", "JetBrains Mono, monospace", "Technical", "--font-heading: 'Inter', system-ui, sans-serif;\n--font-body: 'JetBrains Mono', monospace;"),
    ("Playfair Display, serif", "Source Sans 3, sans-serif", "Classic", "--font-heading: 'Playfair Display', serif;\n--font-body: 'Source Sans 3', sans-serif;"),
    ("Space Grotesk, sans-serif", "IBM Plex Sans, sans-serif", "Modern product", "--font-heading: 'Space Grotesk', sans-serif;\n--font-body: 'IBM Plex Sans', sans-serif;"),
    ("Newsreader, serif", "Inter, system-ui, sans-serif", "Reading", "--font-heading: 'Newsreader', serif;\n--font-body: 'Inter', system-ui, sans-serif;"),
]

struct GGCSSShadowEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let requested = o.values["mode"]?.stringValue ?? slug
        let modes = ["css-shadow", "border-radius", "type-scale", "spacing-calculator", "text-shadow-generator", "glassmorphism-generator", "neumorphism-generator", "neo-brutalism-generator", "css-button-generator", "css-blob-generator", "responsive-font-calculator"]
        let mode = modes.contains(requested) ? requested : "css-shadow"
        var css = ""
        do {
            switch mode {
            case "css-shadow":
                css = "box-shadow: \(ggBoxShadow([GGShadowLayer(x: 0, y: 12, blur: 32, spread: -8, color: "rgba(18,24,38,0.28)") ]));"
            case "border-radius":
                css = "border-radius: \(ggBorderRadius(tl: ggNum(o, "tl", 16), tr: ggNum(o, "tr", 16), br: ggNum(o, "br", 16), bl: ggNum(o, "bl", 16), unit: ggStr(o, "unit", "px")));"
            case "type-scale":
                let scale = ggTypeScale(base: ggNum(o, "base", 16), ratio: ggNum(o, "ratio", 1.25), steps: ggNum(o, "steps", 8))
                css = scale.map { "--step-\($0.step): \($0.css); /* \(ggNumStr($0.px))px */" }.joined(separator: "\n")
            case "spacing-calculator":
                css = ggSpacingScale(base: ggNum(o, "base", 8), steps: ggNum(o, "steps", 8)).enumerated().map { "--space-\($0.offset + 1): \($0.element);" }.joined(separator: "\n")
            case "text-shadow-generator":
                // Options may carry flat x/y/blur/color as a single layer (native surface), else web defaults.
                if ggHas(o, "x") || ggHas(o, "y") || ggHas(o, "color") {
                    let layer = GGShadowLayer(x: ggNumOpt(o, "x") ?? 2, y: ggNumOpt(o, "y") ?? 3, blur: ggNumOpt(o, "blur") ?? 0, spread: nil, color: ggHas(o, "color") ? ggStr(o, "color") : "#111827")
                    css = "text-shadow: \(ggTextShadow([layer]));"
                } else {
                    css = "text-shadow: \(ggTextShadow([GGShadowLayer(x: 2, y: 3, blur: 0, spread: nil, color: "#111827"), GGShadowLayer(x: 5, y: 7, blur: 12, spread: nil, color: "rgba(0,0,0,0.35)") ]));"
                }
            case "glassmorphism-generator":
                css = ggGlassCss(o)
            case "neumorphism-generator":
                css = ggNeoCss(o, mode: ggStr(o, "shape", "flat"))
            case "neo-brutalism-generator":
                css = ggNeoBrutalCss(o)
            case "css-button-generator":
                css = ggButtonCss(ggStr(o, "variant", "solid"), o)
            case "css-blob-generator":
                css = ggBlobCss(seed: ggNum(o, "seed", 1), points: ggNum(o, "points", 8))
            case "responsive-font-calculator":
                let f = try ggFluidClamp(minPx: ggNum(o, "minPx", 16), maxPx: ggNum(o, "maxPx", 36), minVw: ggNum(o, "minVw", 360), maxVw: ggNum(o, "maxVw", 1200))
                css = "font-size: \(f.clamp); /* \(f.calc) */"
            default:
                css = ""
            }
        } catch let e as EngineError {
            throw EngineError.invalidInput(slug: slug, message: e.errorDescription ?? "Invalid input.")
        }
        let pairsSuffix = mode == "type-scale" ? "\n\n/* Suggested pairing: \(ggFontPairs[0].heading) + \(ggFontPairs[0].body) */" : ""
        let text = css + pairsSuffix
        return ggTextOutput(text, metadata: ["mode": .string(mode), "bytes": .number(Double(css.utf8.count))])
    }
}

// MARK: - Palette generator (web: design/color-tools.ts mode=palette)

struct GGPaletteEngine: ToolEngine {
    let slug = "palette-generator"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let base = (input.text?.trimmingCharacters(in: .whitespaces) ?? "").isEmpty ? (ggStr(o, "color", "#3366cc").isEmpty ? "#3366cc" : ggStr(o, "color", "#3366cc")) : (input.text ?? "")
        let harmony = ggStr(o, "harmony", "analogous")
        if !ggHarmonies.contains(harmony) {
            throw ggInvalid(slug, "Unknown harmony \"\(harmony)\". Use \(ggHarmonies.joined(separator: ", ")).")
        }
        let count = Int(ggClamp(ggRoundHalfUp(ggNum(o, "count", 5)), 1, 12))
        let colors = ggHarmonyPalette(base, harmony, count)
        let steps = Int(ggClamp(ggRoundHalfUp(ggNum(o, "steps", 10)), 2, 20))
        let scale = ggShadeScale(base, steps)
        var lines = ["Harmony: \(harmony)", "Palette: \(colors.joined(separator: ", "))", "", "Scale of \(base):"]
        lines += scale.map { "\($0.step): \($0.hex) (\($0.oklch))" }
        let text = lines.joined(separator: "\n")
        var out = ggTextOutput(text, metadata: ["base": .string(base), "harmony": .string(harmony), "colors": .number(Double(colors.count)), "steps": .number(Double(scale.count))])
        out.preview = PreviewPayload(kind: .color, text: text, caption: "\(colors.count) harmonies + \(scale.count) shades")
        return out
    }
}

// MARK: - aspect-ratio / dpi-calculator (web: design/px-to-rem.ts those modes)

struct GGAspectRatioEngine: ToolEngine {
    let slug = "aspect-ratio"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let width = ggNum(o, "width", 1920, 1, 100000), height = ggNum(o, "height", 1080, 1, 100000)
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let g = gcd(Int(ggRoundHalfUp(width)), Int(ggRoundHalfUp(height)))
        let divisor = g == 0 ? 1 : g
        let rw = Int(ggRoundHalfUp(width)) / divisor, rh = Int(ggRoundHalfUp(height)) / divisor
        let targetH = ggNum(o, "targetHeight", 0, 0, 100000)
        var lines = ["Aspect ratio: \(rw):\(rh)", "Decimal: \(ggFixed(width / height, 6))", "Percentage: \(ggFixed(width / height * 100, 2))%"]
        if targetH != 0 { lines.append("At \(ggNumStr(targetH))px height: width \(Int(ggRoundHalfUp(targetH * width / height)))px") }
        let text = lines.joined(separator: "\n")
        return ggTextOutput(text, metadata: ["ratio": .string("\(rw):\(rh)")])
    }
}
struct GGDPIEngine: ToolEngine {
    let slug = "dpi-calculator"
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        let o = input.options
        let width = ggNum(o, "width", 3000, 1, 100000), height = ggNum(o, "height", 2000, 1, 100000)
        let dpi = ggNum(o, "dpi", 300, 1, 100000), inches = ggNum(o, "inches", 0, 0, 1000)
        let printW = inches != 0 ? width / inches : width / dpi
        let printH = inches != 0 ? height / (inches * height / width) : height / dpi
        let target = ggNum(o, "targetInches", 8, 0.1, 100)
        let lines = [
            "At \(ggNumStr(dpi)) DPI: \(ggFixed(printW, 2)) × \(ggFixed(printH, 2)) inches",
            "At 300 DPI: \(ggFixed(width / 300, 2)) × \(ggFixed(height / 300, 2)) inches",
            "At 150 DPI: \(ggFixed(width / 150, 2)) × \(ggFixed(height / 150, 2)) inches",
            "Required DPI for \(ggNumStr(target))in width: \(ggFixed(width / target, 1))",
        ]
        return ggTextOutput(lines.joined(separator: "\n"), metadata: ["dpi": .number(dpi), "inches": .number(ggRoundHalfUp(printW * 100) / 100)])
    }
}
