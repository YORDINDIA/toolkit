import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Region handling (port of applyRegions in helpers/effects.ts)

public struct GFXEffectsRegion: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public enum GFXEffectsRegions {
    public static func apply(data: inout [UInt8], width: Int, height: Int,
                             regions: [GFXEffectsRegion], mode: String,
                             options: GFXEffectsOptions = GFXEffectsOptions(),
                             isCancelled: @Sendable () -> Bool = { false }) throws {
        if regions.isEmpty {
            throw GFXEffectsPixelError.message("Mark at least one region to process.")
        }
        for region in regions {
            if isCancelled() { throw GFXEffectsPixelError.cancelled }
            let x = Int(GFXEffectsPixelOps.clampNum(
                GFXEffectsPixelOps.jsRound(region.x * Double(width)), 0, Double(width - 1)))
            let y = Int(GFXEffectsPixelOps.clampNum(
                GFXEffectsPixelOps.jsRound(region.y * Double(height)), 0, Double(height - 1)))
            let w = Int(GFXEffectsPixelOps.clampNum(
                GFXEffectsPixelOps.jsRound(region.width * Double(width)), 1, Double(width - x)))
            let h = Int(GFXEffectsPixelOps.clampNum(
                GFXEffectsPixelOps.jsRound(region.height * Double(height)), 1, Double(height - y)))
            // Extract sub-image, process, write back (matches getImageData/putImageData).
            var sub = [UInt8](repeating: 0, count: w * h * 4)
            for row in 0..<h {
                let srcStart = ((y + row) * width + x) * 4
                let dstStart = row * w * 4
                sub[dstStart..<(dstStart + w * 4)] = data[srcStart..<(srcStart + w * 4)]
            }
            if mode == "fill" {
                let color = GFXEffectsColor.parseColor(options.color ?? "#000000")
                var i = 0
                while i < sub.count {
                    sub[i] = GFXEffectsPixelOps.clampByte(color.r)
                    sub[i + 1] = GFXEffectsPixelOps.clampByte(color.g)
                    sub[i + 2] = GFXEffectsPixelOps.clampByte(color.b)
                    i += 4
                }
            } else if mode == "blur" {
                try GFXEffectsPixelOps.boxBlur(&sub, w, h, max(1, GFXEffectsPixelOps.num(options.radius, 8)), isCancelled: isCancelled)
            } else {
                var pixelateOptions = options
                if pixelateOptions.size == nil { pixelateOptions.size = 14 }
                // Web passes { size: options.size ?? 14 } only; strength is not applied here.
                pixelateOptions.strength = nil
                try GFXEffectsPixelOps.apply(data: &sub, width: w, height: h,
                                             effect: "pixelate", options: pixelateOptions,
                                             isCancelled: isCancelled)
            }
            for row in 0..<h {
                let dstStart = ((y + row) * width + x) * 4
                let srcStart = row * w * 4
                data[dstStart..<(dstStart + w * 4)] = sub[srcStart..<(srcStart + w * 4)]
            }
        }
    }
}

// MARK: - Image decode/encode

public struct GFXEffectsImage: Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]
    public init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width; self.height = height; self.pixels = pixels
    }
}

public enum GFXEffectsImageIO {
    public static let maxPixels = 40_000_000

    public enum Failure: Error, Sendable {
        case malformed(String)
        case tooLarge(String)
    }

    /// Decode to straight-alpha RGBA, top-down. CGContext only supports
    /// premultiplied surfaces, so unpremultiply afterwards (as browsers do
    /// for getImageData).
    public static func decode(_ data: Data, name: String) throws -> GFXEffectsImage {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw Failure.malformed("\"\(name)\" is empty or could not be decoded. Choose a non-empty image file.")
        }
        let w = image.width, h = image.height
        guard w > 0, h > 0 else {
            throw Failure.malformed("\"\(name)\" is empty or could not be decoded. Choose a non-empty image file.")
        }
        if Int64(w) * Int64(h) > Int64(maxPixels) {
            throw Failure.tooLarge(
                "\"\(name)\" is too large (\(w)×\(h)). Resize it below 40 megapixels first.")
        }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var drew = false
        pixels.withUnsafeMutableBufferPointer { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: colorSpace, bitmapInfo: info) else { return }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            drew = true
        }
        guard drew else {
            throw Failure.malformed("\"\(name)\" is empty or could not be decoded. Choose a non-empty image file.")
        }
        // Unpremultiply into straight alpha.
        var i = 0
        while i < pixels.count {
            let a = Int(pixels[i + 3])
            if a == 0 {
                pixels[i] = 0; pixels[i + 1] = 0; pixels[i + 2] = 0
            } else if a != 255 {
                for c in 0..<3 {
                    let v = Int(pixels[i + c])
                    pixels[i + c] = GFXEffectsPixelOps.clampByte(Double(v) * 255.0 / Double(a))
                }
            }
            i += 4
        }
        return GFXEffectsImage(width: w, height: h, pixels: pixels)
    }

    public static func encodePNG(_ image: GFXEffectsImage) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(image.pixels) as CFData) else {
            throw Failure.malformed("Could not encode the image.")
        }
        let info = CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let cgImage = CGImage(width: image.width, height: image.height,
                                    bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: image.width * 4, space: colorSpace,
                                    bitmapInfo: CGBitmapInfo(rawValue: info),
                                    provider: provider, decode: nil,
                                    shouldInterpolate: false, intent: .defaultIntent) else {
            throw Failure.malformed("Could not encode the image.")
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.malformed("Could not encode the image.")
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw Failure.malformed("Could not encode the image.")
        }
        return Data(out)
    }
}

// MARK: - Option parsing from OptionBag

enum GFXEffectsOptionReader {
    /// Number(options[key]); nil when absent or non-numeric (web NaN semantics).
    static func double(_ input: ToolInput, _ key: String) -> Double? {
        guard input.options.values[key] != nil else { return nil }
        let v = input.options.double(key, default: .nan)
        return v.isFinite ? v : nil
    }

    static func string(_ input: ToolInput, _ key: String) -> String? {
        guard let raw = input.options.values[key] else { return nil }
        return raw.stringValue
    }

    static func parseNumber(_ value: Double?, fallback: Double, _ lo: Double, _ hi: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(hi, max(lo, value))
    }

    /// JS Number.parseFloat(String(value)) equivalent over the option bag.
    static func parseFloatOption(_ input: ToolInput, _ key: String) -> Double? {
        guard let raw = input.options.values[key] else { return nil }
        switch raw {
        case .number(let v): return v.isFinite ? v : nil
        case .string(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        case .list: return nil
        }
    }

    static func effectOptions(_ input: ToolInput) -> GFXEffectsOptions {
        var o = GFXEffectsOptions()
        o.amount = parseFloatOption(input, "amount")
        o.levels = parseFloatOption(input, "levels")
        o.threshold = parseFloatOption(input, "threshold")
        o.radius = parseFloatOption(input, "radius")
        o.size = parseFloatOption(input, "size")
        o.angle = parseFloatOption(input, "angle")
        o.gamma = parseFloatOption(input, "gamma")
        o.hue = parseFloatOption(input, "hue")
        o.color = string(input, "color")
        o.shadow = string(input, "shadow")
        o.highlight = string(input, "highlight")
        o.type = string(input, "type")
        // monochrome !== false
        if let raw = input.options.values["monochrome"], raw.boolValue == false {
            o.monochrome = false
        }
        o.seed = parseFloatOption(input, "seed").map { UInt64(bitPattern: Int64($0)) }
        o.strength = GFXEffectsPixelOps.effectStrength(
            intensity: parseFloatOption(input, "intensity"),
            preset: string(input, "preset") ?? "default")
        return o
    }
}

// MARK: - Engines

private let gfxPresetEffects: [String: String] = [
    "grayscale-image": "grayscale",
    "sepia-filter": "sepia",
    "invert-image": "invert",
    "duotone-generator": "duotone",
    "posterize-image": "posterize",
    "threshold-image": "threshold",
    "emboss-image": "emboss",
    "edge-detection": "edges",
    "photo-to-sketch": "sketch",
    "halftone-generator": "halftone",
    "colorize-image": "colorize",
    "vignette-effect": "vignette",
    "film-grain": "grain",
    "blur-image": "blur",
    "sharpen-image": "sharpen",
    "gamma-correction": "gamma",
    "hue-shift": "hue",
    "solarize-image": "solarize",
]

private let gfxFilmLooks = ["noir", "warm", "matte", "cool", "vintage", "faded"]

func gfxBaseName(_ name: String) -> String {
    var base = (name as NSString).deletingPathExtension
    // Mirror web baseName: strip chars outside [\w.\- ()] to _, max 120.
    let mapped: [Character] = base.unicodeScalars.map { scalar in
        let ok = (scalar.value >= 48 && scalar.value <= 57)
            || (scalar.value >= 65 && scalar.value <= 90)
            || (scalar.value >= 97 && scalar.value <= 122)
            || scalar == "_" || scalar == "." || scalar == "-" || scalar == " " || scalar == "(" || scalar == ")"
        return ok ? Character(scalar) : "_"
    }
    base = String(mapped)
    let trimmed = String(base.prefix(120))
    return trimmed.isEmpty ? "image" : trimmed
}

public struct GFXEffectsEngine: ToolEngine {
    public let slug: String
    public let kind: Kind

    public enum Kind: Sendable {
        case effectDispatch
        case colorBlindness
        case redact
        case pixelate
    }

    public init(slug: String, kind: Kind) {
        self.slug = slug
        self.kind = kind
    }

    private func invalid(_ message: String) -> EngineError {
        .invalidInput(slug: slug, message: message)
    }

    private func loadImage(_ input: ToolInput, progress: ProgressSink) async throws -> (GFXEffectsImage, NamedBytes) {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        guard let file = input.files.first, !file.data.isEmpty else {
            if let file = input.files.first, file.data.isEmpty {
                throw invalid("\"\(file.name)\" is empty. Choose a non-empty image file.")
            }
            throw invalid("Add at least 1 image to run this tool.")
        }
        do {
            let image = try GFXEffectsImageIO.decode(file.data, name: file.name)
            return (image, file)
        } catch GFXEffectsImageIO.Failure.tooLarge(let message) {
            throw EngineError.tooLarge(slug: slug, message: message)
        } catch GFXEffectsImageIO.Failure.malformed(let message) {
            throw invalid(message)
        }
    }

    private func outputImage(_ image: GFXEffectsImage, sourceName: String,
                             suffix: String, metadata: [String: MetadataValue]) throws -> ToolOutput {
        let data: Data
        do {
            data = try GFXEffectsImageIO.encodePNG(image)
        } catch {
            throw EngineError.ioFailure(message: "Could not encode the image.")
        }
        let name = "\(gfxBaseName(sourceName))\(suffix).png"
        let file = NamedBytes(name: name, data: data, typeIdentifier: "image/png")
        return ToolOutput(
            preview: PreviewPayload(kind: .image, data: data, mime: "image/png", width: image.width, height: image.height, caption: name),
            files: [file],
            metadata: metadata)
    }

    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        switch kind {
        case .effectDispatch:
            let (img0, file) = try await loadImage(input, progress: progress)
            var image = img0
            let requested = GFXEffectsOptionReader.string(input, "effect")
                ?? GFXEffectsOptionReader.string(input, "look")
                ?? GFXEffectsOptionReader.string(input, "filter")
                ?? (slug == "image-effects" ? "grayscale" : (slug == "image-filters" ? "image-filters" : slug))
            let effect: String
            if requested == "image-filters" {
                let look = GFXEffectsOptionReader.string(input, "look")
                    ?? GFXEffectsOptionReader.string(input, "filter")
                    ?? "noir"
                effect = gfxFilmLooks.contains(look) ? look : "noir"
            } else {
                effect = gfxPresetEffects[requested] ?? requested
            }
            guard GFXEffectsPixelOps.effectNames.contains(effect) else {
                throw invalid("Unknown effect \"\(requested)\". Choose one of: \(GFXEffectsPixelOps.effectNames.joined(separator: ", ")).")
            }
            let options = GFXEffectsOptionReader.effectOptions(input)
            do {
                try GFXEffectsPixelOps.apply(data: &image.pixels, width: image.width, height: image.height,
                                             effect: effect, options: options,
                                             isCancelled: { progress.isCancelled || Task.isCancelled })
            } catch let e as GFXEffectsPixelError {
                switch e {
                case .message(let m): throw invalid(m)
                case .cancelled: throw EngineError.cancelled
                }
            }
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            await progress.report(100, "\(effect) applied")
            var metadata: [String: MetadataValue] = [
                "effect": .string(requested),
                "width": .number(Double(image.width)),
                "height": .number(Double(image.height)),
                "format": .string("png"),
            ]
            if let s = options.strength { metadata["strength"] = .number(s) }
            return try outputImage(image, sourceName: file.name, suffix: "-edited", metadata: metadata)

        case .colorBlindness:
            let type = GFXEffectsOptionReader.string(input, "type") ?? "deuteranopia"
            if GFXEffectsOptionReader.string(input, "mode") == "palette" || input.files.isEmpty {
                return try paletteOutput(input, type: type)
            }
            guard GFXEffectsPixelOps.colorBlindTypes.contains(type) else {
                throw invalid("Unknown colour-vision type \"\(type)\". Use \(GFXEffectsPixelOps.colorBlindTypes.joined(separator: ", ")).")
            }
            let (img0, file) = try await loadImage(input, progress: progress)
            var image = img0
            var options = GFXEffectsOptions()
            options.type = type
            do {
                try GFXEffectsPixelOps.apply(data: &image.pixels, width: image.width, height: image.height,
                                             effect: "colorblind", options: options,
                                             isCancelled: { progress.isCancelled || Task.isCancelled })
            } catch let e as GFXEffectsPixelError {
                switch e {
                case .message(let m): throw invalid(m)
                case .cancelled: throw EngineError.cancelled
                }
            }
            return try outputImage(image, sourceName: file.name, suffix: "-\(type)", metadata: ["type": .string(type)])

        case .redact:
            let (img0, file) = try await loadImage(input, progress: progress)
            var image = img0
            let mode = GFXEffectsOptionReader.string(input, "mode") ?? "fill"
            let regions = try gfxReadRedactRegions(input)
            var options = GFXEffectsOptions()
            options.color = GFXEffectsOptionReader.string(input, "color") ?? "#000000"
            options.radius = GFXEffectsOptionReader.parseNumber(
                GFXEffectsOptionReader.parseFloatOption(input, "radius"), fallback: 18, 1, 100)
            options.size = GFXEffectsOptionReader.parseNumber(
                GFXEffectsOptionReader.parseFloatOption(input, "size"), fallback: 14, 2, 128)
            do {
                try GFXEffectsRegions.apply(data: &image.pixels, width: image.width, height: image.height,
                                            regions: regions, mode: mode, options: options,
                                            isCancelled: { progress.isCancelled || Task.isCancelled })
            } catch let e as GFXEffectsPixelError {
                switch e {
                case .message(let m): throw invalid(m)
                case .cancelled: throw EngineError.cancelled
                }
            }
            return try outputImage(image, sourceName: file.name, suffix: "-redacted",
                                   metadata: ["mode": .string(mode), "regions": .number(Double(regions.count))])

        case .pixelate:
            let (img0, file) = try await loadImage(input, progress: progress)
            var image = img0
            let scope = GFXEffectsOptionReader.string(input, "scope")
                ?? (slug == "image-pixelate" ? "selection" : "full")
            let sizeValue = GFXEffectsOptionReader.parseFloatOption(input, "size")
            if scope == "selection" {
                let regions = try gfxReadPixelateRegions(input)
                var options = GFXEffectsOptions()
                options.size = GFXEffectsOptionReader.parseNumber(sizeValue, fallback: 14, 2, 128)
                do {
                    try GFXEffectsRegions.apply(data: &image.pixels, width: image.width, height: image.height,
                                                regions: regions, mode: "pixelate", options: options,
                                                isCancelled: { progress.isCancelled || Task.isCancelled })
                } catch let e as GFXEffectsPixelError {
                    switch e {
                    case .message(let m): throw invalid(m)
                    case .cancelled: throw EngineError.cancelled
                    }
                }
            } else {
                var options = GFXEffectsOptions()
                options.size = GFXEffectsOptionReader.parseNumber(sizeValue, fallback: 10, 2, 128)
                do {
                    try GFXEffectsPixelOps.apply(data: &image.pixels, width: image.width, height: image.height,
                                                 effect: "pixelate", options: options)
                } catch let e as GFXEffectsPixelError {
                    switch e {
                    case .message(let m): throw invalid(m)
                    case .cancelled: throw EngineError.cancelled
                    }
                }
            }
            let size = GFXEffectsOptionReader.parseNumber(sizeValue, fallback: 10, 2, 128)
            return try outputImage(image, sourceName: file.name, suffix: "-pixelated",
                                   metadata: ["scope": .string(scope), "size": .number(size)])
        }
    }

    private func paletteOutput(_ input: ToolInput, type: String) throws -> ToolOutput {
        guard GFXEffectsPixelOps.colorBlindTypes.contains(type) else {
            throw invalid("Unknown colour-vision type \"\(type)\". Use \(GFXEffectsPixelOps.colorBlindTypes.joined(separator: ", ")).")
        }
        let raw = (input.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw invalid("Enter one colour per line, for example #ff6b6b, rgb(40,90,200).")
        }
        let colors = raw.components(separatedBy: CharacterSet(charactersIn: "\n,;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !colors.isEmpty, colors.count <= 40 else {
            throw invalid("Enter between 1 and 40 colours.")
        }
        let matrix = GFXEffectsPixelOps.colorblindMatrixPublic(type) ?? [[1.0, 0, 0], [0, 1.0, 0], [0, 0, 1.0]]
        var lines: [String] = []
        for color in colors {
            let rgb = GFXEffectsColor.parseColor(color)
            let simulated = GFXEffectsRGB(
                r: GFXEffectsPixelOps.jsRound(GFXEffectsColor.clamp(
                    matrix[0][0] * rgb.r + matrix[0][1] * rgb.g + matrix[0][2] * rgb.b, 0, 255)),
                g: GFXEffectsPixelOps.jsRound(GFXEffectsColor.clamp(
                    matrix[1][0] * rgb.r + matrix[1][1] * rgb.g + matrix[1][2] * rgb.b, 0, 255)),
                b: GFXEffectsPixelOps.jsRound(GFXEffectsColor.clamp(
                    matrix[2][0] * rgb.r + matrix[2][1] * rgb.g + matrix[2][2] * rgb.b, 0, 255)))
            lines.append("\(GFXEffectsColor.rgbToHex(rgb)) -> \(GFXEffectsColor.rgbToHex(simulated))")
        }
        let text = lines.joined(separator: "\n")
        return ToolOutput(text: text, preview: PreviewPayload(kind: .text, text: text, caption: "\(type) simulation"),
                          metadata: ["type": .string(type), "colors": .number(Double(colors.count))])
    }
}

extension GFXEffectsPixelOps {
    /// Internal matrix lookup exposed for the palette path (no error: caller validates type).
    public static func colorblindMatrixPublic(_ type: String) -> [[Double]]? {
        colorblindMatrix(type)
    }
}

// MARK: - Region option parsing

func gfxParseRegionsJSON(_ text: String) throws -> [GFXEffectsRegion] {
    let data = Data(text.utf8)
    guard let raw = try? JSONSerialization.jsonObject(with: data), let arr = raw as? [Any] else {
        throw EngineError.invalidInput(slug: "", message: "Regions must be a JSON array of {x,y,width,height} values in 0..1.")
    }
    return arr.map { item in
        let dict = item as? [String: Any] ?? [:]
        func num(_ key: String, _ fallback: Double, _ lo: Double, _ hi: Double) -> Double {
            let v: Double?
            if let n = dict[key] as? NSNumber { v = n.doubleValue }
            else if let s = dict[key] as? String { v = Double(s) }
            else { v = nil }
            return GFXEffectsOptionReader.parseNumber(v, fallback: fallback, lo, hi)
        }
        return GFXEffectsRegion(
            x: num("x", 0, 0, 1), y: num("y", 0, 0, 1),
            width: num("width", 0.2, 0.01, 1), height: num("height", 0.1, 0.01, 1))
    }
}

func gfxReadRedactRegions(_ input: ToolInput) throws -> [GFXEffectsRegion] {
    // Explicit regions: JSON string option, or list of JSON strings/objects-as-strings.
    if let text = GFXEffectsOptionReader.string(input, "regions")?.trimmingCharacters(in: .whitespaces), !text.isEmpty {
        do {
            let regions = try gfxParseRegionsJSON(text)
            if regions.isEmpty {
                throw EngineError.invalidInput(slug: input.slug, message: "Mark at least one region to redact.")
            }
            return regions
        } catch let e as EngineError {
            if case .invalidInput(_, let m) = e {
                throw EngineError.invalidInput(slug: input.slug, message: m)
            }
            throw e
        }
    }
    if input.options.list("regions").isEmpty == false {
        var regions: [GFXEffectsRegion] = []
        for entry in input.options.list("regions") {
            let parsed = try gfxParseRegionsJSON("[\(entry)]")
            regions.append(contentsOf: parsed)
        }
        if regions.isEmpty {
            throw EngineError.invalidInput(slug: input.slug, message: "Mark at least one region to redact.")
        }
        return regions
    }
    // Fallback single region from x/y/width/height options (web defaults 0/0/0.2/0.1
    // at this layer; catalog supplies 0.1/0.1/0.3/0.2).
    func opt(_ key: String, _ fallback: Double, _ lo: Double, _ hi: Double) -> Double {
        GFXEffectsOptionReader.parseNumber(
            GFXEffectsOptionReader.parseFloatOption(input, key), fallback: fallback, lo, hi)
    }
    return [GFXEffectsRegion(
        x: opt("x", 0, 0, 1), y: opt("y", 0, 0, 1),
        width: opt("width", 0.2, 0.01, 1), height: opt("height", 0.1, 0.01, 1))]
}

func gfxReadPixelateRegions(_ input: ToolInput) throws -> [GFXEffectsRegion] {
    if let text = GFXEffectsOptionReader.string(input, "regions")?.trimmingCharacters(in: .whitespaces), !text.isEmpty {
        do {
            // Pixelate defaults differ: x/y 0.25, width/height 0.5.
            let data = Data(text.utf8)
            guard let raw = try? JSONSerialization.jsonObject(with: data), let arr = raw as? [Any] else {
                throw EngineError.invalidInput(slug: input.slug, message: "Regions must be a JSON array of {x,y,width,height} values in 0..1.")
            }
            return arr.map { item in
                let dict = item as? [String: Any] ?? [:]
                func num(_ key: String, _ fallback: Double, _ lo: Double, _ hi: Double) -> Double {
                    let v: Double?
                    if let n = dict[key] as? NSNumber { v = n.doubleValue }
                    else if let s = dict[key] as? String { v = Double(s) }
                    else { v = nil }
                    return GFXEffectsOptionReader.parseNumber(v, fallback: fallback, lo, hi)
                }
                return GFXEffectsRegion(
                    x: num("x", 0.25, 0, 1), y: num("y", 0.25, 0, 1),
                    width: num("width", 0.5, 0.01, 1), height: num("height", 0.5, 0.01, 1))
            }
        } catch let e as EngineError {
            throw e
        }
    }
    if !input.options.list("regions").isEmpty {
        var regions: [GFXEffectsRegion] = []
        for entry in input.options.list("regions") {
            let parsed = try gfxReadPixelateRegionsFromText("[\(entry)]", slug: input.slug)
            regions.append(contentsOf: parsed)
        }
        return regions
    }
    // Web: non-array regions fall back to the centre region.
    return [GFXEffectsRegion(x: 0.25, y: 0.25, width: 0.5, height: 0.5)]
}

func gfxReadPixelateRegionsFromText(_ text: String, slug: String) throws -> [GFXEffectsRegion] {
    let data = Data(text.utf8)
    guard let raw = try? JSONSerialization.jsonObject(with: data), let arr = raw as? [Any] else {
        throw EngineError.invalidInput(slug: slug, message: "Regions must be a JSON array of {x,y,width,height} values in 0..1.")
    }
    return arr.map { item in
        let dict = item as? [String: Any] ?? [:]
        func num(_ key: String, _ fallback: Double, _ lo: Double, _ hi: Double) -> Double {
            let v: Double?
            if let n = dict[key] as? NSNumber { v = n.doubleValue }
            else if let s = dict[key] as? String { v = Double(s) }
            else { v = nil }
            return GFXEffectsOptionReader.parseNumber(v, fallback: fallback, lo, hi)
        }
        return GFXEffectsRegion(
            x: num("x", 0.25, 0, 1), y: num("y", 0.25, 0, 1),
            width: num("width", 0.5, 0.01, 1), height: num("height", 0.5, 0.01, 1))
    }
}

// MARK: - Factory

public enum GraphicsEffectsPackage {
    public static func engines() -> [String: any ToolEngine] {
        var map: [String: any ToolEngine] = [:]
        func add(_ slug: String, _ kind: GFXEffectsEngine.Kind) {
            map[slug] = GFXEffectsEngine(slug: slug, kind: kind)
        }
        for slug in [
            "blur-image", "colorize-image", "duotone-generator", "edge-detection",
            "emboss-image", "film-grain", "gamma-correction", "grayscale-image",
            "halftone-generator", "hue-shift", "image-effects", "image-filters",
            "invert-image", "photo-to-sketch", "posterize-image", "sepia-filter",
            "sharpen-image", "solarize-image", "threshold-image", "vignette-effect",
        ] {
            add(slug, .effectDispatch)
        }
        add("image-color-blindness", .colorBlindness)
        add("image-redact", .redact)
        add("image-pixelate", .pixelate)
        add("pixel-art-maker", .pixelate)
        return map
    }
}
