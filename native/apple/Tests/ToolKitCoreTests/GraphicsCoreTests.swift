import XCTest
import Foundation
import ImageIO
import CoreGraphics
@testable import ToolKitCore

final class GraphicsCoreTests: XCTestCase {
    // MARK: helpers

    func run(_ slug: String, files: [NamedBytes] = [], options: [String: OptionValue] = [:], text: String? = nil, progress: ProgressSink = NullProgressSink()) async throws -> ToolOutput {
        let engine = GraphicsCorePackage.engines()[slug]
        XCTAssertNotNil(engine, "missing engine for \(slug)")
        return try await engine!.run(ToolInput(slug: slug, text: text, files: files, options: OptionBag(values: options)), progress: progress)
    }

    func makeImage(w: Int, h: Int, pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let (r, g, b, a) = pixel(x, y)
                let p = (y * w + x) * 4
                // premultiplied storage, matching CGContext below
                bytes[p] = UInt8((Int(r) * Int(a)) / 255)
                bytes[p + 1] = UInt8((Int(g) * Int(a)) / 255)
                bytes[p + 2] = UInt8((Int(b) * Int(a)) / 255)
                bytes[p + 3] = a
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        var img: CGImage?
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            img = ctx.makeImage()
        }
        return img!
    }

    func solid(_ w: Int, _ h: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> CGImage {
        makeImage(w: w, h: h) { _, _ in (r, g, b, a) }
    }

    func encode(_ img: CGImage, uti: String, quality: Double = 1, extra: [CFString: Any] = [:]) -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, uti as CFString, 1, nil)!
        var props = extra
        if quality < 0.999 { props[kCGImageDestinationLossyCompressionQuality] = NSNumber(value: quality) }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return Data(data)
    }

    func pngFile(_ img: CGImage, name: String = "a.png") -> NamedBytes { NamedBytes(name: name, data: encode(img, uti: "public.png"), typeIdentifier: "public.png") }
    func jpegFile(_ img: CGImage, name: String = "a.jpg", quality: Double = 0.95, extra: [CFString: Any] = [:]) -> NamedBytes {
        NamedBytes(name: name, data: encode(img, uti: "public.jpeg", quality: quality, extra: extra), typeIdentifier: "public.jpeg")
    }

    func decodeInfo(_ data: Data) -> (w: Int, h: Int, type: String?) {
        let src = CGImageSourceCreateWithData(data as CFData, nil)!
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        return (img.width, img.height, CGImageSourceGetType(src) as String?)
    }

    func pixelsOf(_ data: Data) -> (w: Int, h: Int, px: [UInt8]) {
        let src = CGImageSourceCreateWithData(data as CFData, nil)!
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        let w = img.width, h = img.height
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let ptr = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (w, h, [UInt8](UnsafeBufferPointer(start: ptr, count: w * h * 4)))
    }

    func pixel(_ px: [UInt8], _ w: Int, _ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
        let p = (y * w + x) * 4
        return (px[p], px[p + 1], px[p + 2], px[p + 3])
    }

    func zipMembers(_ data: Data) -> [(String, Data)] {
        var out: [(String, Data)] = []
        let bytes = [UInt8](data)
        var i = 0
        func u16(_ o: Int) -> Int { Int(bytes[o]) | (Int(bytes[o + 1]) << 8) }
        func u32(_ o: Int) -> Int { Int(bytes[o]) | (Int(bytes[o + 1]) << 8) | (Int(bytes[o + 2]) << 16) | (Int(bytes[o + 3]) << 24) }
        while i + 30 <= bytes.count, bytes[i] == 0x50, bytes[i + 1] == 0x4b, bytes[i + 2] == 0x03, bytes[i + 3] == 0x04 {
            let method = u16(i + 8)
            let size = u32(i + 18)
            let nameLen = u16(i + 26)
            let extraLen = u16(i + 28)
            let name = String(bytes: bytes[(i + 30)..<(i + 30 + nameLen)], encoding: .utf8) ?? "?"
            let start = i + 30 + nameLen + extraLen
            XCTAssertEqual(method, 0, "expected stored member")
            out.append((name, Data(bytes[start..<(start + size)])))
            i = start + size
        }
        return out
    }

    func noiseImage(_ w: Int, _ h: Int, seed: UInt32 = 42) -> CGImage {
        var s = seed
        return makeImage(w: w, h: h) { _, _ in
            s = s &* 1664525 &+ 1013904223
            return (UInt8((s >> 16) & 0xff), UInt8((s >> 8) & 0xff), UInt8(s & 0xff), 255)
        }
    }

    let webpBase64 = "UklGRi4AAABXRUJQVlA4TCIAAAAvD8ADALkyRPQ/dhHR/wCRtk0l3L/hwdOBGMCYAKoO1H8A" // 16x16 lossless gradient (PIL-generated)
    let gifBase64 = "R0lGODlhEAAQAIEAAMgeHgAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAEAAQAAAIHQABCBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFgQEBACH5BAEKAAEALAAAAAAQABAAgR4eyAAAAAAAAAAAAAgdAAEIHEiwoMGDCBMqXMiwocOHECNKnEixosWBAQEAOw==" // 16x16, 2 frames (PIL-generated)

    // MARK: factory

    func testFactoryCovers54Slugs() {
        let expected: Set<String> = ["app-icon-generator", "avif-to-jpg", "avif-to-png", "batch-compress", "batch-convert", "batch-crop", "batch-images", "batch-resize", "batch-rotate", "bmp-to-png", "circle-crop", "color-extractor", "contact-sheet", "favicon-generator", "gif-frames", "gif-to-png", "green-screen-remover", "image-border", "image-combine", "image-compare", "image-compress", "image-convert", "image-crop", "image-dimensions", "image-flip", "image-metadata", "image-palette", "image-resize", "image-rotate", "image-split", "image-to-ascii", "image-to-base64", "image-to-ico", "image-transform", "image-viewer", "image-watermark", "jpg-to-png", "jpg-to-webp", "png-to-jpg", "png-to-webp", "remove-background", "remove-metadata", "remove-white-background", "rounded-corners", "screenshot-stitch-horizontal", "screenshot-stitch-vertical", "signature-extractor", "sprite-sheet-generator", "svg-inspector", "svg-optimizer", "svg-to-png", "svg-tools", "webp-to-jpg", "webp-to-png"]
        XCTAssertEqual(Set(GraphicsCorePackage.engines().keys), expected)
        XCTAssertEqual(GraphicsCorePackage.engines().count, 54)
    }

    // MARK: convert family

    func testConvertPairs() async throws {
        let img = makeImage(w: 16, h: 8) { x, y in (UInt8(x * 12), UInt8(y * 24), 90, x < 4 ? 0 : 255) }
        // jpg-to-png
        var out = try await run("jpg-to-png", files: [jpegFile(img)], options: ["to": .string("png")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.png")
        XCTAssertEqual(out.files[0].name, "a.png")
        // png-to-jpg
        out = try await run("png-to-jpg", files: [pngFile(img)], options: ["to": .string("jpeg")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.jpeg")
        XCTAssertTrue(out.files[0].name.hasSuffix(".jpg"))
        XCTAssertEqual([UInt8](out.files[0].data.prefix(2)), [0xff, 0xd8])
        // bmp-to-png
        let bmp = NamedBytes(name: "a.bmp", data: encode(img, uti: "com.microsoft.bmp"), typeIdentifier: "com.microsoft.bmp")
        out = try await run("bmp-to-png", files: [bmp], options: ["to": .string("png")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.png")
        // gif-to-png
        let gifData = Data(base64Encoded: gifBase64)!
        out = try await run("gif-to-png", files: [NamedBytes(name: "a.gif", data: gifData, typeIdentifier: "com.compuserve.gif")], options: ["to": .string("png")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.png")
        // avif-to-png / avif-to-jpg (encode AVIF via ImageIO in test)
        let avif = NamedBytes(name: "a.avif", data: encode(img, uti: "public.avif"), typeIdentifier: "public.avif")
        out = try await run("avif-to-png", files: [avif], options: ["to": .string("png")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.png")
        out = try await run("avif-to-jpg", files: [avif], options: ["to": .string("jpeg")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.jpeg")
        // image-convert to avif and bmp
        out = try await run("image-convert", files: [pngFile(img)], options: ["format": .string("avif")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.avif")
        out = try await run("image-convert", files: [pngFile(img)], options: ["format": .string("bmp")])
        XCTAssertEqual([UInt8](out.files[0].data.prefix(2)), [0x42, 0x4d])
        // alpha preserved in PNG output
        out = try await run("image-convert", files: [pngFile(img)], options: ["format": .string("png")])
        let px = pixelsOf(out.files[0].data)
        XCTAssertEqual(pixel(px.px, px.w, 0, 0).3, 0, "transparent pixel must stay transparent")
    }

    func testWebPDecodeAndEncodeUnsupported() async throws {
        let webp = Data(base64Encoded: webpBase64)!
        let file = NamedBytes(name: "a.webp", data: webp, typeIdentifier: "org.webmproject.webp")
        var out = try await run("webp-to-png", files: [file], options: ["to": .string("png")])
        XCTAssertEqual(decodeInfo(out.files[0].data).w, 16)
        out = try await run("webp-to-jpg", files: [file], options: ["to": .string("jpeg")])
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.jpeg")
        // WebP encode: honest unsupported(codec), never PNG bytes labeled webp.
        for slug in ["jpg-to-webp", "png-to-webp"] {
            do {
                _ = try await run(slug, files: [pngFile(solid(8, 8, 255, 0, 0))], options: ["to": .string("webp")])
                XCTFail("\(slug) should throw unsupported")
            } catch let e as EngineError {
                guard case .unsupported = e else { XCTFail("expected unsupported, got \(e)"); return }
            }
        }
        do {
            _ = try await run("image-convert", files: [pngFile(solid(8, 8, 0, 255, 0))], options: ["format": .string("webp")])
            XCTFail("image-convert webp should throw")
        } catch let e as EngineError {
            guard case .unsupported = e else { XCTFail("expected unsupported, got \(e)"); return }
        }
        // GIF encode via ImageIO is supported; the bytes must be real GIF.
        do {
            let out = try await run("image-convert", files: [pngFile(solid(8, 8, 0, 0, 255))], options: ["format": .string("gif")])
            let data = try XCTUnwrap(out.files.first?.data)
            XCTAssertEqual([UInt8](data.prefix(4)), [0x47, 0x49, 0x46, 0x38], "expected GIF89a magic bytes")
        }
    }

    func testBatchConvertZip() async throws {
        let out = try await run("batch-convert", files: [pngFile(solid(8, 8, 255, 0, 0), name: "one.png"), pngFile(solid(8, 8, 0, 0, 255), name: "two.png")],
                                options: ["format": .string("png"), "batch": .bool(true)])
        XCTAssertEqual(out.files.count, 1)
        XCTAssertEqual(out.files[0].name, "converted-png.zip")
        XCTAssertEqual(zipMembers(out.files[0].data).map(\.0), ["one.png", "two.png"])
    }

    // MARK: compress / resize / crop / rotate

    func testCompressShrinksNoisyJPEG() async throws {
        let noisy = noiseImage(64, 64)
        let original = jpegFile(noisy, quality: 1.0)
        let out = try await run("image-compress", files: [original], options: ["quality": .number(25), "format": .string("jpeg")])
        XCTAssertLessThan(out.files[0].data.count, original.data.count)
        XCTAssertEqual(decodeInfo(out.files[0].data).type, "public.jpeg")
        // batch compress -> zip
        let out2 = try await run("batch-compress", files: [original, jpegFile(solid(16, 16, 10, 20, 30), name: "b.jpg")],
                                 options: ["quality": .number(25), "format": .string("jpeg"), "batch": .bool(true)])
        XCTAssertEqual(out2.files[0].name, "compressed-images.zip")
    }

    func testResizeExactDimensions() async throws {
        let img = makeImage(w: 16, h: 8) { x, y in (UInt8(x * 9), UInt8(y * 9), 40, 255) }
        var out = try await run("image-resize", files: [pngFile(img)], options: ["width": .number(8)])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [8, 4])
        out = try await run("image-resize", files: [pngFile(img)], options: ["width": .number(8), "height": .number(8), "lockAspect": .bool(false)])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [8, 8])
        out = try await run("image-resize", files: [pngFile(img)], options: ["mode": .string("contain"), "width": .number(8), "height": .number(8), "lockAspect": .bool(false)])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [8, 8])
        do {
            _ = try await run("image-resize", files: [pngFile(img)])
            XCTFail("resize without size should throw")
        } catch let e as EngineError {
            guard case .invalidInput = e else { XCTFail("got \(e)"); return }
        }
    }

    func testBatchResizeZipNames() async throws {
        let out = try await run("batch-resize", files: [pngFile(solid(16, 8, 255, 0, 0), name: "one.png"), pngFile(solid(16, 8, 0, 255, 0), name: "two.png")],
                                options: ["width": .number(8), "batch": .bool(true)])
        XCTAssertEqual(out.files[0].name, "resized-images.zip")
        let members = zipMembers(out.files[0].data)
        XCTAssertEqual(members.map(\.0), ["one-resized.png", "two-resized.png"])
        XCTAssertEqual(decodeInfo(members[0].1).w, 8)
    }

    func testCropAspectAndRect() async throws {
        let img = makeImage(w: 16, h: 8) { x, y in (UInt8(x * 9), UInt8(y * 9), 40, 255) }
        var out = try await run("image-crop", files: [pngFile(img)], options: ["aspect": .string("1:1")])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [8, 8])
        let outB = try await run("batch-crop", files: [pngFile(img, name: "one.png"), pngFile(img, name: "two.png")],
                                 options: ["aspect": .string("1:1"), "batch": .bool(true)])
        XCTAssertEqual(outB.files[0].name, "cropped-images.zip")
        XCTAssertEqual(zipMembers(outB.files[0].data).map(\.0), ["one-cropped.png", "two-cropped.png"])
        out = try await run("image-crop", files: [pngFile(img)], options: ["x": .number(4), "y": .number(2), "width": .number(6), "height": .number(4)])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [6, 4])
    }

    func testRotateFlipAndEXIF() async throws {
        let img = makeImage(w: 16, h: 8) { x, _ in x < 8 ? (255, 0, 0, 255) : (0, 0, 255, 255) }
        var out = try await run("image-rotate", files: [pngFile(img)], options: ["angle": .number(90), "mode": .string("rotate")])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [8, 16])
        // flip horizontal: left becomes blue
        out = try await run("image-flip", files: [pngFile(img)], options: ["flip": .string("horizontal"), "mode": .string("flip")])
        var px = pixelsOf(out.files[0].data)
        XCTAssertGreaterThan(Int(pixel(px.px, px.w, 0, 4).2), 180, "left pixel should be blue after flipH")
        XCTAssertGreaterThan(Int(pixel(px.px, px.w, px.w - 1, 4).0), 180, "right pixel should be red after flipH")
        // batch-rotate zip
        let outB = try await run("batch-rotate", files: [pngFile(img, name: "one.png"), pngFile(img, name: "two.png")],
                                 options: ["angle": .number(180), "mode": .string("batch-rotate"), "batch": .bool(true)])
        XCTAssertEqual(outB.files[0].name, "transformed-images.zip")
        XCTAssertEqual(zipMembers(outB.files[0].data).count, 2)
        // image-transform
        let outT = try await run("image-transform", files: [pngFile(img, name: "one.png"), pngFile(img, name: "two.png")],
                                 options: ["angle": .number(0), "flipH": .bool(true), "mode": .string("transform"), "batch": .bool(true)])
        XCTAssertEqual(zipMembers(outT.files[0].data).count, 2)
        // EXIF orientation 6: stored 16x8, top-left stored pixel red -> displayed 8x16, red at top-right.
        let stored = makeImage(w: 16, h: 8) { x, y in (x < 4 && y < 4) ? (255, 0, 0, 255) : (0, 0, 255, 255) }
        let oriented = jpegFile(stored, name: "exif.jpg", quality: 1.0, extra: [kCGImagePropertyOrientation: NSNumber(value: 6)])
        out = try await run("image-rotate", files: [oriented], options: ["angle": .number(0), "mode": .string("rotate")])
        let info = decodeInfo(out.files[0].data)
        XCTAssertEqual([info.w, info.h], [8, 16], "EXIF 6 must swap dimensions")
        px = pixelsOf(out.files[0].data)
        XCTAssertGreaterThan(Int(pixel(px.px, px.w, px.w - 1, 0).0), 150, "stored top-left must land top-right after EXIF 6 correction")
        XCTAssertGreaterThan(Int(pixel(px.px, px.w, 0, 0).2), 150)
    }

    // MARK: border family

    func testBorderRoundedCircle() async throws {
        let img = solid(16, 8, 200, 40, 40)
        var out = try await run("image-border", files: [pngFile(img)], options: ["shape": .string("border"), "padding": .number(4), "border": .number(2), "shadowBlur": .number(0), "shadowX": .number(0), "shadowY": .number(0)])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [28, 20])
        out = try await run("rounded-corners", files: [pngFile(img)], options: ["shape": .string("rounded"), "radius": .number(2)])
        let px = pixelsOf(out.files[0].data)
        XCTAssertEqual([px.w, px.h], [16, 8])
        XCTAssertLessThan(pixel(px.px, px.w, 0, 0).3, 100, "rounded corner must be mostly transparent (anti-aliased clip)")
        XCTAssertEqual(pixel(px.px, px.w, 8, 4).3, 255)
        out = try await run("circle-crop", files: [pngFile(img)], options: ["shape": .string("circle")])
        let px2 = pixelsOf(out.files[0].data)
        XCTAssertEqual([px2.w, px2.h], [8, 8])
        XCTAssertEqual(pixel(px2.px, px2.w, 0, 0).3, 0)
    }

    // MARK: combine / compare / palette / metadata

    func testCombineAndStitch() async throws {
        let a = pngFile(solid(16, 8, 255, 0, 0), name: "a.png")
        let b = pngFile(solid(16, 8, 0, 0, 255), name: "b.png")
        var out = try await run("image-combine", files: [a, b], options: ["axis": .string("grid")])
        let i1 = decodeInfo(out.files[0].data)
        XCTAssertGreaterThan(i1.w, 16); XCTAssertGreaterThan(i1.h, 8)
        out = try await run("screenshot-stitch-vertical", files: [a, b], options: ["axis": .string("vertical")])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [16, 16])
        out = try await run("screenshot-stitch-horizontal", files: [a, b], options: ["axis": .string("horizontal")])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [32, 8])
    }

    func testCompareMetrics() async throws {
        let a = pngFile(solid(16, 8, 255, 0, 0), name: "a.png")
        let same = pngFile(solid(16, 8, 255, 0, 0), name: "b.png")
        let diff = pngFile(solid(16, 8, 0, 0, 255), name: "b.png")
        var out = try await run("image-compare", files: [a, same], options: ["mode": .string("difference")])
        XCTAssertEqual(out.metadata["identical"], .bool(true))
        XCTAssertEqual(out.metadata["meanDifference"], .number(0))
        out = try await run("image-compare", files: [a, diff], options: ["mode": .string("difference")])
        XCTAssertEqual(out.metadata["identical"], .bool(false))
        if case .number(let m) = out.metadata["meanDifference"]! { XCTAssertGreaterThan(m, 0) } else { XCTFail("meanDifference") }
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [16, 8])
    }

    func testPaletteAndColorExtractor() async throws {
        let img = makeImage(w: 32, h: 16) { x, _ in x < 16 ? (255, 0, 0, 255) : (0, 0, 255, 255) }
        for slug in ["image-palette", "color-extractor"] {
            let out = try await run(slug, files: [pngFile(img)], options: ["count": .number(2)])
            XCTAssertTrue(out.text!.contains("#ff0000") || out.text!.contains("#0000ff"), out.text ?? "")
            XCTAssertEqual(out.files.first?.name, "palette.png")
            XCTAssertGreaterThan(out.text!.components(separatedBy: "\n").count, 1)
            if case .number(let n) = out.metadata["colors"]! { XCTAssertGreaterThanOrEqual(n, 1) }
        }
    }

    func testDimensionsMetadataRemoveMetadata() async throws {
        let img = solid(24, 12, 30, 60, 90)
        let outD = try await run("image-dimensions", files: [pngFile(img, name: "pic.png")])
        XCTAssertTrue(outD.text!.contains("Width: 24 px"))
        XCTAssertTrue(outD.text!.contains("Height: 12 px"))
        XCTAssertTrue(outD.text!.contains("Aspect ratio: 2:1"))
        // JPEG with GPS + orientation
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: NSNumber(value: 12.5), kCGImagePropertyGPSLongitude: NSNumber(value: -45.25)]
        let exifFile = jpegFile(img, name: "geo.jpg", extra: [kCGImagePropertyGPSDictionary: gps])
        let outM = try await run("image-metadata", files: [exifFile])
        XCTAssertTrue(outM.text!.contains("Dimensions: 24×12"), outM.text ?? "")
        XCTAssertTrue(outM.text!.contains("GPS"), outM.text ?? "")
        let outR = try await run("remove-metadata", files: [exifFile])
        let src = CGImageSourceCreateWithData(outR.files[0].data as CFData, nil)!
        let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
        XCTAssertNil(p?["{GPS}"], "GPS must be removed: \(String(describing: p))")
        XCTAssertTrue(outR.files[0].name.hasSuffix("-clean.jpg"))
        XCTAssertEqual(decodeInfo(outR.files[0].data).w, 24)
    }

    // MARK: ascii / base64 / viewer / watermark / split / background

    func testAsciiBase64Viewer() async throws {
        let img = makeImage(w: 32, h: 16) { x, y in (UInt8(x * 6), UInt8(y * 12), 80, 255) }
        let outA = try await run("image-to-ascii", files: [pngFile(img)], options: ["columns": .number(20), "rows": .number(10)])
        let lines = outA.text!.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 10)
        XCTAssertTrue(lines.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        let outB = try await run("image-to-base64", files: [pngFile(img)])
        XCTAssertTrue(outB.text!.hasPrefix("data:image/png;base64,"), String(outB.text!.prefix(40)))
        let outV = try await run("image-viewer", files: [pngFile(img)])
        XCTAssertEqual(outV.files[0].name, "image-viewer.html")
        XCTAssertTrue(String(data: outV.files[0].data, encoding: .utf8)!.contains("data:image/png;base64,"))
    }

    func testWatermarkAndSplit() async throws {
        let img = solid(32, 16, 240, 240, 240)
        let outW = try await run("image-watermark", files: [pngFile(img)], options: ["text": .string("TEST"), "mode": .string("stamp"), "tile": .bool(false), "fontSize": .number(10)])
        XCTAssertEqual([decodeInfo(outW.files[0].data).w, decodeInfo(outW.files[0].data).h], [32, 16])
        let before = pixelsOf(pngFile(img).data).px
        let after = pixelsOf(outW.files[0].data).px
        XCTAssertNotEqual(before, after, "watermark must change pixels")
        do {
            _ = try await run("image-watermark", files: [pngFile(img)], options: ["text": .string("")])
            XCTFail("empty watermark should throw")
        } catch let e as EngineError { guard case .invalidInput = e else { XCTFail("\(e)"); return } }
        let outS = try await run("image-split", files: [pngFile(solid(16, 16, 90, 90, 200))], options: ["rows": .number(2), "columns": .number(2)])
        XCTAssertEqual(outS.files.map(\.name), ["tile-01-01.png", "tile-01-02.png", "tile-02-01.png", "tile-02-02.png"])
        XCTAssertEqual(decodeInfo(outS.files[0].data).w, 8)
    }

    func testRemoveBackgroundFamily() async throws {
        // white bg, red center
        let white = makeImage(w: 16, h: 16) { x, y in
            (x >= 6 && x < 10 && y >= 6 && y < 10) ? (255, 0, 0, 255) : (255, 255, 255, 255)
        }
        var out = try await run("remove-white-background", files: [pngFile(white)], options: ["mode": .string("white"), "tolerance": .number(8), "feather": .number(4)])
        var px = pixelsOf(out.files[0].data)
        XCTAssertEqual(pixel(px.px, px.w, 0, 0).3, 0)
        XCTAssertEqual(pixel(px.px, px.w, 8, 8).3, 255)
        out = try await run("remove-background", files: [pngFile(white)], options: ["mode": .string("plain"), "tolerance": .number(8), "feather": .number(4)])
        px = pixelsOf(out.files[0].data)
        XCTAssertEqual(pixel(px.px, px.w, 0, 0).3, 0)
        // green screen
        let green = makeImage(w: 16, h: 16) { x, y in
            (x >= 6 && x < 10 && y >= 6 && y < 10) ? (255, 0, 0, 255) : (0, 255, 0, 255)
        }
        out = try await run("green-screen-remover", files: [pngFile(green)], options: ["mode": .string("green"), "tolerance": .number(20), "feather": .number(5)])
        px = pixelsOf(out.files[0].data)
        XCTAssertEqual(pixel(px.px, px.w, 0, 0).3, 0)
        XCTAssertEqual(pixel(px.px, px.w, 8, 8).3, 255)
        // signature: small black scribble on white 64x32
        let sig = makeImage(w: 64, h: 32) { x, y in
            (x >= 28 && x < 36 && y >= 14 && y < 18) ? (0, 0, 0, 255) : (255, 255, 255, 255)
        }
        out = try await run("signature-extractor", files: [pngFile(sig)], options: ["mode": .string("signature"), "threshold": .number(170)])
        let info = decodeInfo(out.files[0].data)
        XCTAssertLessThan(info.w, 64)
        XCTAssertLessThan(info.h, 32)
    }

    // MARK: batch-images / contact / sprite / favicon / gif

    func testBatchImagesAndContactSheet() async throws {
        let img = solid(16, 8, 120, 40, 200)
        let out = try await run("batch-images", files: [pngFile(img, name: "one.png"), pngFile(img, name: "two.png")],
                                options: ["format": .string("png")])
        XCTAssertEqual(out.files.first?.name, "processed-images.zip")
        XCTAssertEqual(zipMembers(out.files[0].data).map(\.0), ["one-processed.png", "two-processed.png"])
        XCTAssertEqual(out.files.count, 3) // zip + members (web parity)
        let outC = try await run("contact-sheet", files: [pngFile(img, name: "a.png"), pngFile(img, name: "b.png")],
                                 options: ["columns": .number(2), "captions": .bool(false), "cellSize": .number(360)])
        XCTAssertEqual(outC.files[0].name, "contact-sheet.png")
        XCTAssertGreaterThan(decodeInfo(outC.files[0].data).w, 16)
    }

    func testSpriteSheet() async throws {
        let out = try await run("sprite-sheet-generator", files: [pngFile(solid(8, 8, 255, 0, 0), name: "red.png"), pngFile(solid(8, 8, 0, 0, 255), name: "blue.png")],
                                options: ["columns": .number(2)])
        XCTAssertEqual(out.files.map(\.name), ["sprite-sheet.png", "sprite-sheet.css", "sprite-sheet.json"])
        XCTAssertEqual([decodeInfo(out.files[0].data).w, decodeInfo(out.files[0].data).h], [16, 8])
        let css = String(data: out.files[1].data, encoding: .utf8)!
        XCTAssertTrue(css.contains(".sprite-red"))
        let json = String(data: out.files[2].data, encoding: .utf8)!
        XCTAssertTrue(json.contains("\"red\""))
    }

    func testFaviconFamilyAndICO() async throws {
        let img = solid(32, 32, 20, 30, 200)
        // image-to-ico: header magic + PNG payloads
        let outICO = try await run("image-to-ico", files: [pngFile(img)], options: ["source": .string("file")])
        let ico = outICO.files.first { $0.name == "favicon.ico" }?.data
        XCTAssertNotNil(ico)
        let b = [UInt8](ico!)
        XCTAssertEqual(Array(b[0..<4]), [0, 0, 1, 0])
        let count = Int(b[4]) | (Int(b[5]) << 8)
        XCTAssertEqual(count, 6)
        let firstSize = Int(b[6])
        let payloadSize = Int(b[14]) | (Int(b[15]) << 8) | (Int(b[16]) << 16) | (Int(b[17]) << 24)
        let payloadOffset = Int(b[18]) | (Int(b[19]) << 8) | (Int(b[20]) << 16) | (Int(b[21]) << 24)
        XCTAssertEqual(firstSize, 16)
        XCTAssertEqual(Array(b[payloadOffset..<(payloadOffset + 4)]), [137, 80, 78, 71], "ICO payload must be PNG")
        XCTAssertGreaterThan(payloadSize, 0)
        XCTAssertEqual(payloadOffset, 6 + count * 16)
        XCTAssertTrue(outICO.files.contains { $0.name == "icons.zip" })
        // favicon-generator from image
        let outF = try await run("favicon-generator", files: [pngFile(img)], options: ["source": .string("logo")])
        XCTAssertTrue(outF.files.contains { $0.name == "favicon.ico" })
        XCTAssertTrue(outF.files.contains { $0.name == "apple-touch-icon.png" })
        XCTAssertTrue(outF.files.contains { $0.name == "icons.zip" })
        // favicon from text
        let outT = try await run("favicon-generator", options: ["source": .string("text")], text: "A")
        XCTAssertTrue(outT.files.contains { $0.name == "favicon-32.png" })
        // app-icon-generator
        let outA = try await run("app-icon-generator", files: [pngFile(img)], options: ["source": .string("app")])
        XCTAssertTrue(outA.files.contains { $0.name == "icon-1024x1024.png" })
        XCTAssertTrue(outA.files.contains { $0.name == "icon-20x20.png" })
        XCTAssertTrue(outA.files.contains { $0.name == "icons.zip" })
        XCTAssertEqual(outA.files.first { $0.name == "icon-20x20.png" }.map { decodeInfo($0.data).w }, 20)
    }

    func testGifFrames() async throws {
        let gifData = Data(base64Encoded: gifBase64)!
        let src = CGImageSourceCreateWithData(gifData as CFData, nil)
        XCTAssertNotNil(src)
        let count = src.map { CGImageSourceGetCount($0) } ?? 0
        XCTAssertGreaterThanOrEqual(count, 1)
        let out = try await run("gif-frames", files: [NamedBytes(name: "a.gif", data: gifData, typeIdentifier: "com.compuserve.gif")], options: ["source": .string("frames")])
        XCTAssertEqual(out.files[0].name, "gif-frames.zip")
        let members = zipMembers(out.files[0].data)
        XCTAssertEqual(members.count, count)
        XCTAssertEqual(members.first?.0, "frame-001.png")
        XCTAssertEqual(decodeInfo(members[0].1).type, "public.png")
    }

    // MARK: SVG

    func testSVGTools() async throws {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"8\"><rect width=\"16\" height=\"8\" fill=\"red\"/></svg>"
        let file = NamedBytes(name: "a.svg", data: Data(svg.utf8), typeIdentifier: "public.svg-image")
        let outI = try await run("svg-inspector", files: [file], options: ["mode": .string("inspect")])
        XCTAssertTrue(outI.text!.contains("Valid: yes"), outI.text ?? "")
        XCTAssertTrue(outI.text!.contains("rect(1)"))
        let evil = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"8\"><!-- c --><script>alert(1)</script><rect width=\"16\" height=\"8\" fill=\"red\" onclick=\"x()\"/></svg>"
        let outO = try await run("svg-optimizer", files: [NamedBytes(name: "b.svg", data: Data(evil.utf8), typeIdentifier: "public.svg-image")], options: ["mode": .string("optimize")])
        let optimized = outO.files[0].data
        let text = String(data: optimized, encoding: .utf8)!
        XCTAssertFalse(text.lowercased().contains("<script"))
        XCTAssertFalse(text.contains("onclick"))
        XCTAssertTrue(text.contains("<rect"))
        let outV = try await run("svg-tools", files: [file], options: ["mode": .string("view")])
        XCTAssertEqual(outV.files[0].name, "image.svg")
        #if os(macOS)
        let outP = try await run("svg-to-png", files: [file], options: ["mode": .string("rasterize")])
        XCTAssertEqual([decodeInfo(outP.files[0].data).w, decodeInfo(outP.files[0].data).h], [16, 8])
        XCTAssertEqual(decodeInfo(outP.files[0].data).type, "public.png")
        #else
        do {
            _ = try await run("svg-to-png", files: [file], options: ["mode": .string("rasterize")])
            XCTFail("expected unsupported on iOS")
        } catch let e as EngineError { guard case .unsupported = e else { XCTFail("\(e)"); return } }
        #endif
        // masks unsupported on macOS raster path
        #if os(macOS)
        let masked = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"8\"><mask><rect width=\"16\" height=\"8\" fill=\"white\"/></mask><rect width=\"16\" height=\"8\" fill=\"red\" mask=\"url(#m)\"/></svg>"
        do {
            _ = try await run("svg-to-png", files: [NamedBytes(name: "m.svg", data: Data(masked.utf8), typeIdentifier: "public.svg-image")], options: ["mode": .string("rasterize")])
            XCTFail("mask SVG should throw unsupported")
        } catch let e as EngineError { guard case .unsupported = e else { XCTFail("\(e)"); return } }
        #endif
    }

    // MARK: negative paths

    final class CancelSink: ProgressSink, @unchecked Sendable {
        func report(_ fraction: Double, _ label: String?) async {}
        var isCancelled: Bool { true }
    }

    func testInvalidAndCancelled() async throws {
        do {
            _ = try await run("image-resize", files: [NamedBytes(name: "x.png", data: Data("not an image".utf8), typeIdentifier: "public.png")], options: ["width": .number(8)])
            XCTFail("malformed should throw")
        } catch let e as EngineError {
            guard case .invalidInput = e else { XCTFail("got \(e)"); return }
            XCTAssertEqual(e.code, "malformed")
        }
        do {
            _ = try await run("image-resize", files: [], options: ["width": .number(8)])
            XCTFail("missing file should throw")
        } catch let e as EngineError {
            guard case .invalidInput = e else { XCTFail("got \(e)"); return }
        }
        do {
            _ = try await run("batch-resize", files: [pngFile(solid(8, 8, 1, 2, 3), name: "a.png")], options: ["width": .number(4)], progress: CancelSink())
            XCTFail("cancelled should throw")
        } catch let e as EngineError {
            XCTAssertEqual(e, .cancelled)
        }
    }
}
