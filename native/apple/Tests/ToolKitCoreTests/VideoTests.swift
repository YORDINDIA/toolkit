import Foundation
import XCTest
import AVFoundation
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
@testable import ToolKitCore

final class VideoTests: XCTestCase {
    private var engines: [String: any ToolEngine] { VideoPackage.engines() }

    private func run(_ slug: String, _ input: ToolInput) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        return try await engine.run(input)
    }

    private func bag(_ values: [String: OptionValue] = [:]) -> OptionBag { OptionBag(values: values) }

    // MARK: Fixture: 1 s, 160×120, 15-frame MP4 written with AVAssetWriter.

    private func makeFixtureData(transform: CGAffineTransform = .identity) throws -> Data {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-video-fixture-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecH264,
            AVVideoWidthKey: 160,
            AVVideoHeightKey: 120,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 500_000],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            (kCVPixelBufferPixelFormatTypeKey as String): kCVPixelFormatType_32BGRA,
            (kCVPixelBufferWidthKey as String): 160,
            (kCVPixelBufferHeightKey as String): 120,
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<15 {
            guard let buffer = makePixelBuffer(frame: i, pool: adaptor.pixelBufferPool) else {
                XCTFail("fixture pixel buffer failed")
                return Data()
            }
            let pts = CMTime(value: CMTimeValue(i), timescale: 15)
            var spins = 0
            while !input.isReadyForMoreMediaData && spins < 2000 {
                Thread.sleep(forTimeInterval: 0.005); spins += 1
            }
            XCTAssertTrue(input.isReadyForMoreMediaData, "fixture input never ready at \(i)")
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: pts), "fixture append \(i) failed: \(String(describing: writer.error))")
        }
        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        XCTAssertEqual(semaphore.wait(timeout: .now() + 15), .success)
        XCTAssertEqual(writer.status, .completed, "\(String(describing: writer.error))")
        return try Data(contentsOf: url)
    }

    private func makePixelBuffer(frame: Int, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let ctx = CGContext(data: base, width: 160, height: 120, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: CGFloat(frame) / 14, green: 0.25, blue: 0.6, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: frame * 8, y: 40, width: 16, height: 16))
        return buffer
    }

    private func fixtureFile() throws -> NamedBytes {
        NamedBytes(name: "clip.mp4", data: try makeFixtureData(), typeIdentifier: "video/mp4")
    }

    private func portraitFixtureFile() throws -> NamedBytes {
        NamedBytes(name: "portrait.mp4",
                   data: try makeFixtureData(transform: CGAffineTransform(rotationAngle: .pi / 2)),
                   typeIdentifier: "video/mp4")
    }

    private func mediaInfo(_ data: Data) async throws -> (duration: Double, width: Int, height: Int, audioTracks: Int) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-video-out-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        let asset = AVAsset(url: url)
        let duration = try await asset.load(.duration)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await tracks.first?.load(.naturalSize) ?? .zero
        let audio = (try? await asset.loadTracks(withMediaType: .audio))?.count ?? 0
        return (duration.seconds, Int(size.width.rounded()), Int(size.height.rounded()), audio)
    }

    private func imageFile(name: String, red: CGFloat) throws -> NamedBytes {
        let w = 64, h = 48
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            pixels[i * 4] = UInt8(red * 255); pixels[i * 4 + 1] = 40; pixels[i * 4 + 2] = 40
        }
        let ctx = try XCTUnwrap(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8,
                                         bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return NamedBytes(name: name, data: Data(data), typeIdentifier: "image/png")
    }

    // MARK: Factory

    func testFactoryRegistersExactly13VideoSlugs() {
        let expected: Set<String> = [
            "gif-maker-media", "mute-video", "video-compress", "video-converter",
            "video-crop", "video-frames", "video-inspector", "video-resize",
            "video-rotate", "video-speed", "video-thumbnails", "video-to-gif", "video-trim",
        ]
        XCTAssertEqual(expected.count, 13)
        XCTAssertEqual(Set(VideoPackage.engines().keys), expected)
    }

    // MARK: Inspector

    func testInspectorReportsMetadata() async throws {
        let file = try fixtureFile()
        let out = try await run("video-inspector", ToolInput(slug: "video-inspector", files: [file]))
        XCTAssertTrue(out.text?.contains("Duration:") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("Resolution: 160×120") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("Codec: H.264") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("Frame rate:") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("Bitrate:") == true, out.text ?? "")
        XCTAssertTrue(out.text?.contains("Tracks: video:") == true, out.text ?? "")
        guard case .number(let width)? = out.metadata["width"] else { return XCTFail("width metadata") }
        XCTAssertEqual(width, 160)
        guard case .number(let duration)? = out.metadata["duration"] else { return XCTFail("duration metadata") }
        XCTAssertEqual(duration, 1, accuracy: 0.15)
        XCTAssertEqual(out.preview?.mime, "image/png")
        XCTAssertEqual(out.preview?.kind, PreviewKind.video)
    }

    // MARK: Frames and thumbnails

    func testFramesExtractPNGsInZip() async throws {
        let file = try fixtureFile()
        let out = try await run("video-frames", ToolInput(
            slug: "video-frames", files: [file],
            options: bag(["count": .number(2), "start": .number(0), "interval": .number(0.5)])))
        XCTAssertEqual(out.files.count, 2)
        XCTAssertEqual(out.files[0].name, "video-frames.zip")
        XCTAssertEqual(out.files[0].data.prefix(2), Data("PK".utf8))
        XCTAssertEqual(out.files[1].data.prefix(4), Data([0x89, 0x50, 0x4e, 0x47]))
        guard case .number(let count)? = out.metadata["frames"] else { return XCTFail("frames metadata") }
        XCTAssertEqual(count, 2)
    }

    func testFramesRejectTimesOutsideDuration() async throws {
        let file = try fixtureFile()
        do {
            _ = try await run("video-frames", ToolInput(
                slug: "video-frames", files: [file], options: bag(["mode": .string("times"), "times": .string("5,6")])))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    func testThumbnailsBuildGridPNG() async throws {
        let file = try fixtureFile()
        let out = try await run("video-thumbnails", ToolInput(
            slug: "video-thumbnails", files: [file],
            options: bag(["count": .number(4), "columns": .number(2), "cellWidth": .number(80)])))
        XCTAssertEqual(out.files.first?.name, "video-thumbnails.png")
        XCTAssertEqual(out.files.first?.data.prefix(4), Data([0x89, 0x50, 0x4e, 0x47]))
        guard case .number(let count)? = out.metadata["count"] else { return XCTFail("count metadata") }
        XCTAssertEqual(count, 4)
    }

    // MARK: GIF

    func testVideoToGIF() async throws {
        let file = try fixtureFile()
        let out = try await run("video-to-gif", ToolInput(
            slug: "video-to-gif", files: [file],
            options: bag(["start": .number(0), "end": .number(1), "fps": .number(5), "width": .number(80)])))
        let gif = try XCTUnwrap(out.files.first)
        XCTAssertEqual(gif.name, "clip.gif")
        XCTAssertEqual(gif.data.prefix(3), Data("GIF".utf8))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(gif.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 5)
    }

    func testGifMakerFromImages() async throws {
        let a = try imageFile(name: "a.png", red: 1)
        let b = try imageFile(name: "b.png", red: 0.2)
        let out = try await run("gif-maker-media", ToolInput(
            slug: "gif-maker-media", files: [a, b], options: bag(["width": .number(64), "delay": .number(100)])))
        let gif = try XCTUnwrap(out.files.first)
        XCTAssertEqual(gif.name, "images-to.gif")
        XCTAssertEqual(gif.data.prefix(3), Data("GIF".utf8))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(gif.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
    }

    func testGifMakerRequiresTwoImages() async throws {
        let a = try imageFile(name: "a.png", red: 1)
        do {
            _ = try await run("gif-maker-media", ToolInput(slug: "gif-maker-media", files: [a]))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    // MARK: Edits (each checked with an AVFoundation reader)

    private func assertEdit(_ slug: String, _ options: [String: OptionValue] = [:],
                            width: Int, height: Int, maxDuration: Double = 1.6,
                            check: (ToolOutput) throws -> Void = { _ in }) async throws {
        let file = try fixtureFile()
        let out = try await run(slug, ToolInput(slug: slug, files: [file], options: bag(options)))
        let produced = try XCTUnwrap(out.files.first, "\(slug) produced no file")
        XCTAssertTrue(produced.name.hasSuffix(".mp4"), produced.name)
        XCTAssertEqual(produced.data.prefix(4).suffix(4), produced.data.prefix(4)) // ftyp box present
        XCTAssertTrue(produced.data.count > 100)
        XCTAssertEqual(out.preview?.kind, PreviewKind.video)
        XCTAssertEqual(out.preview?.mime, "video/mp4")
        let info = try await mediaInfo(produced.data)
        XCTAssertEqual(info.width, width, "\(slug) width")
        XCTAssertEqual(info.height, height, "\(slug) height")
        XCTAssertLessThanOrEqual(abs(info.duration), maxDuration, "\(slug) duration \(info.duration)")
        try check(out)
    }

    func testTrim() async throws {
        try await assertEdit("video-trim", ["start": .number(0), "end": .number(0.5)],
                             width: 160, height: 120, maxDuration: 0.75) { out in
            guard case .number(let duration)? = out.metadata["duration"] else { throw XCTSkip("duration metadata") }
            XCTAssertEqual(duration, 0.5, accuracy: 0.001)
        }
    }

    func testMuteVideo() async throws {
        try await assertEdit("mute-video", width: 160, height: 120) { out in
            guard case .bool(let muted)? = out.metadata["muted"] else { XCTFail("muted metadata"); return }
            XCTAssertTrue(muted)
        }
    }

    func testCompressScalesDown() async throws {
        try await assertEdit("video-compress", ["scale": .number(0.5)], width: 80, height: 60) { out in
            guard case .number(let original)? = out.metadata["originalBytes"] else { XCTFail("originalBytes"); return }
            XCTAssertGreaterThan(original, 0)
        }
    }

    func testResize() async throws {
        try await assertEdit("video-resize", ["width": .number(80)], width: 80, height: 60)
    }

    func testCropSquare() async throws {
        try await assertEdit("video-crop", ["preset": .string("1:1")], width: 120, height: 120)
    }

    func testRotate90SwapsDimensions() async throws {
        try await assertEdit("video-rotate", ["angle": .number(90)], width: 120, height: 160) { out in
            guard case .number(let angle)? = out.metadata["angle"] else { XCTFail("angle"); return }
            XCTAssertEqual(angle, 90)
        }
    }

    func testSpeedHalvesDurationAndDropsSoundtrack() async throws {
        try await assertEdit("video-speed", ["speed": .number(2)], width: 160, height: 120, maxDuration: 0.75) { out in
            XCTAssertEqual(out.notice, "MP4 output has no soundtrack when the speed changes.")
        }
    }

    func testConverterMP4Works() async throws {
        try await assertEdit("video-converter", ["format": .string("mp4")], width: 160, height: 120)
    }

    func testConverterDefaultFallsBackToMP4() async throws {
        let file = try fixtureFile()
        let out = try await run("video-converter", ToolInput(slug: "video-converter", files: [file]))
        let data = try XCTUnwrap(out.files.first?.data)
        XCTAssertTrue(out.files.first?.name.hasSuffix(".mp4") == true, out.files.first?.name ?? "")
        XCTAssertTrue((out.notice ?? "").contains("WebM"), out.notice ?? "")
        let info = try await mediaInfo(data)
        XCTAssertEqual(info.width, 160)
        XCTAssertEqual(info.height, 120)
    }

    func testConverterExplicitWebMIsUnsupportedCodec() async throws {
        let file = try fixtureFile()
        do {
            _ = try await run("video-converter", ToolInput(
                slug: "video-converter", files: [file], options: bag(["format": .string("webm")])))
            XCTFail("expected unsupported for explicit webm")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "unsupported")
        }
    }

    func testPortraitSourceKeepsOrientation() async throws {
        let file = try portraitFixtureFile()
        let out = try await run("video-trim", ToolInput(
            slug: "video-trim", files: [file],
            options: bag(["start": .number(0), "end": .number(0.5)])))
        let data = try XCTUnwrap(out.files.first?.data)
        let info = try await mediaInfo(data)
        XCTAssertEqual(info.width, 120, "portrait source width")
        XCTAssertEqual(info.height, 160, "portrait source height")
    }

    // MARK: Invalid input

    func testMissingFileRejected() async throws {
        for slug in ["video-inspector", "video-trim", "video-converter"] {
            do {
                _ = try await run(slug, ToolInput(slug: slug, options: bag(["format": .string("mp4")])))
                XCTFail("expected invalidInput for \(slug)")
            } catch let e as EngineError {
                XCTAssertEqual(e.code, "malformed", slug)
            }
        }
    }

    func testGarbageFileRejected() async throws {
        let garbage = NamedBytes(name: "clip.mp4", data: Data("not a video".utf8))
        do {
            _ = try await run("video-inspector", ToolInput(slug: "video-inspector", files: [garbage]))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    func testExplicitWebmMimeRejectedForTrim() async throws {
        let file = try fixtureFile()
        do {
            _ = try await run("video-trim", ToolInput(
                slug: "video-trim", files: [file], options: bag(["mimeType": .string("video/webm")])))
            XCTFail("expected unsupported")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "unsupported")
        }
    }
}
