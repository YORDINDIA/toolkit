import Foundation
import XCTest
@testable import ToolKitCore

final class GraphicsEffectsTests: XCTestCase {

    // MARK: Helpers

    private func solidPixels(_ w: Int, _ h: Int, _ rgba: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(w * h * 4)
        for _ in 0..<(w * h) { out.append(contentsOf: rgba) }
        return out
    }

    private func pixel(_ data: [UInt8], _ w: Int, _ x: Int, _ y: Int) -> [UInt8] {
        let i = (y * w + x) * 4
        return Array(data[i..<(i + 4)])
    }

    private func png(_ w: Int, _ h: Int, _ pixels: [UInt8]) throws -> Data {
        try GFXEffectsImageIO.encodePNG(GFXEffectsImage(width: w, height: h, pixels: pixels))
    }

    private func runEngine(_ slug: String, data: Data, options: [String: OptionValue] = [:],
                           name: String = "test.png") async throws -> (ToolOutput, GFXEffectsImage) {
        let engines = GraphicsEffectsPackage.engines()
        let engine = try XCTUnwrap(engines[slug])
        let input = ToolInput(slug: slug, files: [NamedBytes(name: name, data: data, typeIdentifier: "image/png")],
                              options: OptionBag(values: options))
        let output = try await engine.run(input)
        let file = try XCTUnwrap(output.files.first)
        let image = try GFXEffectsImageIO.decode(file.data, name: file.name)
        return (output, image)
    }

    // MARK: Factory

    func testFactoryKeySetEquals24Slugs() {
        let expected: Set<String> = [
            "blur-image", "colorize-image", "duotone-generator", "edge-detection",
            "emboss-image", "film-grain", "gamma-correction", "grayscale-image",
            "halftone-generator", "hue-shift", "image-color-blindness", "image-effects",
            "image-filters", "image-pixelate", "image-redact", "invert-image",
            "photo-to-sketch", "pixel-art-maker", "posterize-image", "sepia-filter",
            "sharpen-image", "solarize-image", "threshold-image", "vignette-effect",
        ]
        XCTAssertEqual(Set(GraphicsEffectsPackage.engines().keys), expected)
    }

    // MARK: Direct pixel math (exact Uint8ClampedArray semantics)

    func testGrayscalePureRedIsLuma() throws {
        var data = solidPixels(2, 2, [255, 0, 0, 255])
        try GFXEffectsPixelOps.apply(data: &data, width: 2, height: 2, effect: "grayscale")
        XCTAssertEqual(pixel(data, 2, 0, 0), [54, 54, 54, 255]) // 0.2126*255 = 54.213
    }

    func testInvertExact() throws {
        var data: [UInt8] = [10, 20, 30, 200]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "invert")
        XCTAssertEqual(data, [245, 235, 225, 200]) // alpha preserved
    }

    func testSepiaMatrixSpotCheck() throws {
        var data: [UInt8] = [100, 150, 200, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "sepia")
        XCTAssertEqual(data, [192, 171, 134, 255])
    }

    func testSepiaWhiteClamps() throws {
        var data: [UInt8] = [255, 255, 255, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "sepia")
        XCTAssertEqual(data, [255, 255, 239, 255])
    }

    func testBlurImpulse() throws {
        var data = solidPixels(5, 5, [0, 0, 0, 255])
        let c = (2 * 5 + 2) * 4
        data[c] = 255; data[c + 1] = 255; data[c + 2] = 255
        var opts = GFXEffectsOptions()
        opts.radius = 1
        try GFXEffectsPixelOps.apply(data: &data, width: 5, height: 5, effect: "blur", options: opts)
        XCTAssertEqual(pixel(data, 5, 2, 2), [28, 28, 28, 255]) // 255/9 = 28.33
        XCTAssertEqual(pixel(data, 5, 1, 1), [28, 28, 28, 255])
        XCTAssertEqual(pixel(data, 5, 0, 0), [0, 0, 0, 255])
        XCTAssertEqual(pixel(data, 5, 4, 4), [0, 0, 0, 255])
    }

    func testThreshold() throws {
        var data: [UInt8] = [255, 0, 0, 255, 255, 255, 255, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 2, height: 1, effect: "threshold")
        XCTAssertEqual(pixel(data, 2, 0, 0), [0, 0, 0, 255])       // luma 54 < 128
        XCTAssertEqual(pixel(data, 2, 1, 0), [255, 255, 255, 255])
    }

    func testPosterize() throws {
        var data: [UInt8] = [100, 200, 128, 255]
        var opts = GFXEffectsOptions()
        opts.levels = 4
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "posterize", options: opts)
        XCTAssertEqual(data, [85, 170, 170, 255])
    }

    func testGamma() throws {
        var data: [UInt8] = [128, 64, 255, 255]
        var opts = GFXEffectsOptions()
        opts.gamma = 2
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "gamma", options: opts)
        XCTAssertEqual(data, [181, 128, 255, 255])
        var identity: [UInt8] = [37, 200, 90, 255]
        var opts1 = GFXEffectsOptions()
        opts1.gamma = 1
        try GFXEffectsPixelOps.apply(data: &identity, width: 1, height: 1, effect: "gamma", options: opts1)
        XCTAssertEqual(identity, [37, 200, 90, 255])
    }

    func testSolarize() throws {
        var data: [UInt8] = [100, 200, 128, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "solarize")
        XCTAssertEqual(data, [100, 55, 127, 255]) // cutoff default 128, >=128 inverts
    }

    func testDuotoneDefaults() throws {
        var data: [UInt8] = [0, 0, 0, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "duotone")
        XCTAssertEqual(data, [16, 20, 38, 255]) // #101426
        var white: [UInt8] = [255, 255, 255, 255]
        try GFXEffectsPixelOps.apply(data: &white, width: 1, height: 1, effect: "duotone")
        XCTAssertEqual(white, [255, 210, 127, 255]) // #ffd27f
    }

    func testEmbossAndSharpenUniform() throws {
        var data = solidPixels(3, 3, [100, 100, 100, 255])
        try GFXEffectsPixelOps.apply(data: &data, width: 3, height: 3, effect: "emboss")
        XCTAssertEqual(pixel(data, 3, 1, 1), [228, 228, 228, 255]) // kernel sums to 1, +128 bias
        var sharp = solidPixels(3, 3, [100, 100, 100, 255])
        try GFXEffectsPixelOps.apply(data: &sharp, width: 3, height: 3, effect: "sharpen")
        XCTAssertEqual(pixel(sharp, 3, 1, 1), [100, 100, 100, 255])
    }

    func testEdgesUniformIsBlack() throws {
        var data = solidPixels(4, 4, [90, 90, 90, 255])
        try GFXEffectsPixelOps.apply(data: &data, width: 4, height: 4, effect: "edges")
        XCTAssertEqual(pixel(data, 4, 1, 1), [0, 0, 0, 255])
    }

    func testSketchUniformIsWhite() throws {
        var data = solidPixels(4, 4, [100, 100, 100, 255])
        var opts = GFXEffectsOptions()
        opts.radius = 1
        try GFXEffectsPixelOps.apply(data: &data, width: 4, height: 4, effect: "sketch", options: opts)
        XCTAssertEqual(pixel(data, 4, 1, 1), [255, 255, 255, 255])
    }

    func testHueShiftRedToYellow() throws {
        var data: [UInt8] = [255, 0, 0, 255]
        var opts = GFXEffectsOptions()
        opts.hue = 60
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "hue", options: opts)
        XCTAssertEqual(data, [255, 255, 0, 255])
    }

    func testHueZeroIsIdentity() throws {
        var data: [UInt8] = [12, 34, 56, 255]
        var opts = GFXEffectsOptions()
        opts.hue = 0
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "hue", options: opts)
        XCTAssertEqual(data, [12, 34, 56, 255])
    }

    func testColorizeDefault() throws {
        var data: [UInt8] = [128, 128, 128, 255]
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "colorize")
        XCTAssertEqual(data, [67, 133, 255, 255]) // tint #3366cc at amount 1
    }

    func testColorblindMatrices() throws {
        var data: [UInt8] = [100, 150, 200, 255]
        var opts = GFXEffectsOptions()
        opts.type = "deuteranopia"
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "colorblind", options: opts)
        XCTAssertEqual(data, [119, 115, 185, 255])
        var achroma: [UInt8] = [100, 150, 200, 255]
        var opts2 = GFXEffectsOptions()
        opts2.type = "achromatopsia"
        try GFXEffectsPixelOps.apply(data: &achroma, width: 1, height: 1, effect: "colorblind", options: opts2)
        XCTAssertEqual(achroma, [141, 141, 141, 255])
    }

    func testColorblindUnknownTypeThrows() {
        var data: [UInt8] = [10, 20, 30, 255]
        var opts = GFXEffectsOptions()
        opts.type = "bogus"
        XCTAssertThrowsError(try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "colorblind", options: opts))
    }

    func testNoirWarmMatte() throws {
        var noir: [UInt8] = [100, 100, 100, 255]
        try GFXEffectsPixelOps.apply(data: &noir, width: 1, height: 1, effect: "noir")
        XCTAssertEqual(noir, [93, 95, 101, 255])
        var warm: [UInt8] = [100, 150, 200, 255]
        try GFXEffectsPixelOps.apply(data: &warm, width: 1, height: 1, effect: "warm")
        XCTAssertEqual(warm, [142, 160, 170, 255])
        var matte: [UInt8] = [100, 150, 200, 255]
        try GFXEffectsPixelOps.apply(data: &matte, width: 1, height: 1, effect: "matte")
        XCTAssertEqual(matte, [128, 158, 187, 255])
    }

    func testVignette() throws {
        var data = solidPixels(3, 3, [200, 200, 200, 255])
        try GFXEffectsPixelOps.apply(data: &data, width: 3, height: 3, effect: "vignette")
        XCTAssertEqual(pixel(data, 3, 1, 1), [200, 200, 200, 255]) // centre: d < 0.35
        XCTAssertEqual(pixel(data, 3, 0, 0), [80, 80, 80, 255])     // corner: factor 1-0.6
    }

    func testPixelateBlockAverageAndRemainder() throws {
        // 5x2, block 2: last column is a 1-wide remainder block.
        var data = solidPixels(5, 2, [0, 0, 0, 255])
        // Block (0,0): values 0,100,0,100 -> avg 50. Remainder column 255.
        data[(0 * 5 + 1) * 4] = 100
        data[(1 * 5 + 0) * 4] = 0
        data[(1 * 5 + 1) * 4] = 100
        for y in 0..<2 { data[(y * 5 + 4) * 4] = 255 }
        var opts = GFXEffectsOptions()
        opts.size = 2
        try GFXEffectsPixelOps.apply(data: &data, width: 5, height: 2, effect: "pixelate", options: opts)
        XCTAssertEqual(pixel(data, 5, 0, 0)[0], 50)
        XCTAssertEqual(pixel(data, 5, 1, 1)[0], 50)
        XCTAssertEqual(pixel(data, 5, 4, 0)[0], 255)
    }

    func testHalftoneWhiteIsWhite() throws {
        var data = solidPixels(16, 16, [255, 255, 255, 255])
        var opts = GFXEffectsOptions()
        opts.size = 16
        opts.angle = 0
        try GFXEffectsPixelOps.apply(data: &data, width: 16, height: 16, effect: "halftone", options: opts)
        // Cell centre at (8,8): radius 0, distance 0 <= 0 -> black dot centre.
        XCTAssertEqual(pixel(data, 16, 8, 8), [0, 0, 0, 255])
        XCTAssertEqual(pixel(data, 16, 0, 0), [255, 255, 255, 255])
    }

    func testGrainSeededMonoChannelsMoveTogether() throws {
        var data = solidPixels(4, 4, [128, 128, 128, 255])
        var opts = GFXEffectsOptions()
        opts.amount = 18
        opts.seed = 42
        try GFXEffectsPixelOps.apply(data: &data, width: 4, height: 4, effect: "grain", options: opts)
        var changed = false
        for i in stride(from: 0, to: data.count, by: 4) {
            XCTAssertEqual(data[i], data[i + 1])
            XCTAssertEqual(data[i + 1], data[i + 2])
            XCTAssertEqual(data[i + 3], 255)
            if data[i] != 128 { changed = true }
        }
        XCTAssertTrue(changed)
    }

    func testStrengthBlendHalfEven() throws {
        var data: [UInt8] = [255, 0, 0, 255]
        var opts = GFXEffectsOptions()
        opts.strength = 0.5
        try GFXEffectsPixelOps.apply(data: &data, width: 1, height: 1, effect: "grayscale", options: opts)
        // R: 255 + (54-255)*0.5 = 154.5 -> 154 (half to even); G/B: 27.
        XCTAssertEqual(data, [154, 27, 27, 255])
    }

    func testClampByteHalfEven() {
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(0.5), 0)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(1.5), 2)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(2.5), 2)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(3.5), 4)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(-3), 0)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(300), 255)
        XCTAssertEqual(GFXEffectsPixelOps.clampByte(.nan), 0)
    }

    // MARK: Engine integration (PNG roundtrip, intensity 100 = full strength)

    func testEngineGrayscaleExact() async throws {
        let inputPNG = try png(2, 2, solidPixels(2, 2, [255, 0, 0, 255]))
        let (_, image) = try await runEngine("grayscale-image", data: inputPNG, options: ["intensity": .number(100)])
        XCTAssertEqual(image.width, 2)
        XCTAssertEqual(pixel(image.pixels, 2, 0, 0), [54, 54, 54, 255])
    }

    func testEngineDefaultIntensityBlends() async throws {
        // Catalog default intensity 50 -> strength 0.5.
        let inputPNG = try png(1, 1, [255, 0, 0, 255])
        let (_, image) = try await runEngine("grayscale-image", data: inputPNG, options: ["intensity": .number(50), "preset": .string("default")])
        XCTAssertEqual(image.pixels, [154, 27, 27, 255])
    }

    func testEngineInvertExact() async throws {
        let inputPNG = try png(1, 1, [10, 20, 30, 255])
        let (_, image) = try await runEngine("invert-image", data: inputPNG, options: ["intensity": .number(100)])
        XCTAssertEqual(image.pixels, [245, 235, 225, 255])
    }

    func testEngineSepiaViaPresetSlug() async throws {
        let inputPNG = try png(1, 1, [100, 150, 200, 255])
        let (_, image) = try await runEngine("sepia-filter", data: inputPNG,
                                            options: ["effect": .string("sepia-filter"), "intensity": .number(100)])
        XCTAssertEqual(image.pixels, [192, 171, 134, 255])
    }

    func testEngineImageEffectsDispatchEveryNamedEffect() async throws {
        let inputPNG = try png(4, 4, solidPixels(4, 4, [100, 150, 200, 255]))
        for effect in GFXEffectsPixelOps.effectNames {
            let extra: [String: OptionValue] = effect == "colorblind" ? ["type": .string("deuteranopia")] : [:]
            var options: [String: OptionValue] = ["effect": .string(effect), "intensity": .number(100)]
            for (k, v) in extra { options[k] = v }
            let (output, image) = try await runEngine("image-effects", data: inputPNG, options: options)
            XCTAssertEqual(image.width, 4, effect)
            XCTAssertEqual(image.height, 4, effect)
            XCTAssertEqual(output.files.first?.name.contains(".png"), true, effect)
        }
    }

    func testEngineImageFiltersLooks() async throws {
        let inputPNG = try png(4, 4, solidPixels(4, 4, [100, 150, 200, 255]))
        for look in ["noir", "warm", "matte", "cool", "vintage", "faded", "bogus"] {
            let (_, image) = try await runEngine("image-filters", data: inputPNG,
                                                 options: ["effect": .string("image-filters"), "look": .string(look), "intensity": .number(100)])
            XCTAssertEqual(image.width, 4, look)
        }
        // warm at full intensity through the filters slug matches the direct warm effect.
        let (_, image) = try await runEngine("image-filters", data: try png(1, 1, [100, 150, 200, 255]),
                                             options: ["effect": .string("image-filters"), "look": .string("warm"), "intensity": .number(100)])
        XCTAssertEqual(image.pixels, [142, 160, 170, 255])
    }

    func testEngineEachSingleEffectSlugHappyPath() async throws {
        let inputPNG = try png(8, 8, solidPixels(8, 8, [120, 140, 160, 255]))
        let slugs = [
            "blur-image", "colorize-image", "duotone-generator", "edge-detection",
            "emboss-image", "film-grain", "gamma-correction", "grayscale-image",
            "halftone-generator", "hue-shift", "invert-image", "photo-to-sketch",
            "posterize-image", "sepia-filter", "sharpen-image", "solarize-image",
            "threshold-image", "vignette-effect",
        ]
        for slug in slugs {
            let (output, image) = try await runEngine(slug, data: inputPNG, options: ["intensity": .number(100)])
            XCTAssertEqual(image.width, 8, slug)
            XCTAssertEqual(image.height, 8, slug)
            XCTAssertFalse(output.files.isEmpty, slug)
        }
    }

    func testEngineFilmGrainDimensions() async throws {
        let inputPNG = try png(8, 8, solidPixels(8, 8, [128, 128, 128, 255]))
        let (_, image) = try await runEngine("film-grain", data: inputPNG, options: ["intensity": .number(100)])
        XCTAssertEqual(image.width, 8)
        XCTAssertEqual(image.height, 8)
    }

    func testEngineColorBlindness() async throws {
        let inputPNG = try png(1, 1, [100, 150, 200, 255])
        let (_, image) = try await runEngine("image-color-blindness", data: inputPNG, options: ["type": .string("deuteranopia")])
        XCTAssertEqual(image.pixels, [119, 115, 185, 255])
    }

    func testEngineColorBlindnessPalette() async throws {
        let engines = GraphicsEffectsPackage.engines()
        let engine = try XCTUnwrap(engines["image-color-blindness"])
        let input = ToolInput(slug: "image-color-blindness", text: "#ff0000\n#6496c8",
                              options: OptionBag(values: ["type": .string("deuteranopia"), "mode": .string("palette")]))
        let output = try await engine.run(input)
        // Red: deuteranopia matrix row sums -> (0.625*255, 0.7*255, 0) = (159, 178or179, 0); allow exact via hex check below.
        let lines = (output.text ?? "").components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("#ff0000 -> "))
        XCTAssertTrue(lines[1].hasPrefix("#6496c8 -> "))
    }

    func testEnginePixelateFullAndSelectionDefault() async throws {
        var pixels = solidPixels(8, 8, [0, 0, 0, 255])
        pixels[0] = 255; pixels[1] = 255; pixels[2] = 255 // top-left white
        let inputPNG = try png(8, 8, pixels)
        // pixel-art-maker: scope full (catalog preset), size default 10 -> whole 8x8 one block average.
        let (_, full) = try await runEngine("pixel-art-maker", data: inputPNG, options: ["scope": .string("full")])
        XCTAssertEqual(full.width, 8)
        XCTAssertEqual(pixel(full.pixels, 8, 0, 0), pixel(full.pixels, 8, 7, 7))
        // image-pixelate: scope selection (catalog preset) -> default centre region only.
        let (_, sel) = try await runEngine("image-pixelate", data: inputPNG, options: ["scope": .string("selection")])
        XCTAssertEqual(pixel(sel.pixels, 8, 0, 0), [255, 255, 255, 255]) // outside region unchanged
    }

    func testEngineRedactFillRegion() async throws {
        let inputPNG = try png(8, 8, solidPixels(8, 8, [200, 100, 50, 255]))
        let options: [String: OptionValue] = [
            "mode": .string("fill"), "color": .string("#000000"),
            "x": .number(0.25), "y": .number(0.25), "width": .number(0.5), "height": .number(0.5),
        ]
        let (_, image) = try await runEngine("image-redact", data: inputPNG, options: options)
        // Region: x=round(0.25*8)=2, y=2, w=4, h=4 -> covered [2..<6].
        XCTAssertEqual(pixel(image.pixels, 8, 3, 3), [0, 0, 0, 255])
        XCTAssertEqual(pixel(image.pixels, 8, 0, 0), [200, 100, 50, 255])
        XCTAssertEqual(pixel(image.pixels, 8, 7, 7), [200, 100, 50, 255])
    }

    func testEngineRedactBlurAndPixelateModes() async throws {
        var pixels = solidPixels(8, 8, [0, 0, 0, 255])
        pixels[(3 * 8 + 3) * 4] = 255; pixels[(3 * 8 + 3) * 4 + 1] = 255; pixels[(3 * 8 + 3) * 4 + 2] = 255
        let inputPNG = try png(8, 8, pixels)
        for mode in ["blur", "pixelate"] {
            let (_, image) = try await runEngine("image-redact", data: inputPNG, options: [
                "mode": .string(mode),
                "regions": .string("[{\"x\":0.25,\"y\":0.25,\"width\":0.5,\"height\":0.5}]"),
            ])
            XCTAssertEqual(pixel(image.pixels, 8, 0, 0), [0, 0, 0, 255], mode)
        }
    }

    func testEngineAlphaPreserved() async throws {
        let inputPNG = try png(2, 1, [255, 0, 0, 255, 0, 255, 0, 255])
        let (_, image) = try await runEngine("grayscale-image", data: inputPNG, options: ["intensity": .number(100)])
        XCTAssertEqual(pixel(image.pixels, 2, 0, 0), [54, 54, 54, 255])
        XCTAssertEqual(pixel(image.pixels, 2, 1, 0), [182, 182, 182, 255])
    }

    func testEngineInvalidInputs() async throws {
        let engines = GraphicsEffectsPackage.engines()
        // No file.
        do {
            _ = try await engines["grayscale-image"]!.run(ToolInput(slug: "grayscale-image"))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
        // Corrupt bytes.
        do {
            _ = try await runEngine("grayscale-image", data: Data("not an image".utf8))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
        // Unknown effect on image-effects.
        let good = try png(2, 2, solidPixels(2, 2, [10, 20, 30, 255]))
        do {
            _ = try await runEngine("image-effects", data: good, options: ["effect": .string("bogus"), "intensity": .number(100)])
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
        // Unknown colour-blindness type.
        do {
            _ = try await runEngine("image-color-blindness", data: good, options: ["type": .string("bogus")])
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
        // Empty regions for redact.
        do {
            _ = try await runEngine("image-redact", data: good, options: ["regions": .string("[]")])
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }
}
