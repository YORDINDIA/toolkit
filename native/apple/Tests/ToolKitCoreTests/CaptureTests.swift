import Foundation
import XCTest
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import AVFoundation
import CoreVideo
@testable import ToolKitCore

final class CaptureTests: XCTestCase {
    private var engines: [String: any ToolEngine] { CapturePackage.engines() }

    private func run(_ slug: String, _ input: ToolInput) async throws -> ToolOutput {
        let engine = try XCTUnwrap(engines[slug], "missing engine for \(slug)")
        return try await engine.run(input)
    }

    private func bag(_ values: [String: OptionValue]) -> OptionBag { OptionBag(values: values) }

    func testFactoryRegistersExactly5CaptureSlugs() {
        XCTAssertEqual(Set(CapturePackage.engines().keys),
                       ["qr-scanner", "screen-recorder", "voice-recorder", "webcam-photo", "webcam-recorder"])
        XCTAssertEqual(CapturePackage.engines().count, 5)
    }

    // MARK: QR payload parsing (pure)

    func testPayloadParserKinds() {
        XCTAssertEqual(QRPayloadParser.parse("https://example.com/x").kind, .url)
        let wifi = QRPayloadParser.parse(#"WIFI:T:WPA;S:Home\;Net;P:p\:ss;H:true;;"#)
        XCTAssertEqual(wifi.kind, .wifi)
        XCTAssertEqual(wifi.fields["ssid"], "Home;Net")
        XCTAssertEqual(wifi.fields["password"], "p:ss")
        XCTAssertEqual(wifi.fields["hidden"], "true")
        let mail = QRPayloadParser.parse("mailto:a@example.com?subject=Hi%20there")
        XCTAssertEqual(mail.kind, .email)
        XCTAssertEqual(mail.fields["address"], "a@example.com")
        XCTAssertEqual(mail.fields["subject"], "Hi there")
        XCTAssertEqual(QRPayloadParser.parse("MATMSG:TO:a@example.com;SUB:Yo;BODY:Hi;;").fields["address"], "a@example.com")
        XCTAssertEqual(QRPayloadParser.parse("tel:+15551234").kind, .phone)
        XCTAssertEqual(QRPayloadParser.parse("SMSTO:+15551234:hello").kind, .sms)
        XCTAssertEqual(QRPayloadParser.parse("geo:1.5,2.5").kind, .geo)
        let card = QRPayloadParser.parse("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Ada Lovelace\r\nEMAIL:ada@example.com\r\nEND:VCARD")
        XCTAssertEqual(card.kind, .contact)
        XCTAssertEqual(card.fields["name"], "Ada Lovelace")
        XCTAssertEqual(QRPayloadParser.parse("plain hello").kind, .text)
        XCTAssertEqual(QRPayloadParser.parse("ada@example.com").kind, .email)
    }

    // MARK: QR detection round-trip

    private func qrPNGData(_ payload: String, size: Int = 512) throws -> Data {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        let img = try XCTUnwrap(filter.outputImage)
        // Scale with nearest neighbour onto white with a quiet zone so Vision
        // sees a crisp code matching a real printed QR.
        let scale: CGFloat = CGFloat(size) / img.extent.width
        let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let quiet: CGFloat = 48
        let canvas = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: scaled.extent.width + quiet * 2, height: scaled.extent.height + quiet * 2))
        let placed = scaled.transformed(by: CGAffineTransform(translationX: quiet, y: quiet))
        let composited = placed.composited(over: canvas)
        let ctx = CIContext()
        let cg = try XCTUnwrap(ctx.createCGImage(composited, from: composited.extent))
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testQRScannerDetectsGeneratedQRImage() async throws {
        let png = try qrPNGData("https://example.com/toolkit")
        let out = try await run("qr-scanner", ToolInput(
            slug: "qr-scanner",
            files: [NamedBytes(name: "code.png", data: png, typeIdentifier: "image/png")]))
        XCTAssertEqual(out.text?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines), "https://example.com/toolkit")
        XCTAssertEqual(out.preview?.kind, .table)
        XCTAssertEqual(out.preview?.text, "1. [url] https://example.com/toolkit")
        XCTAssertEqual(out.metadata["count"], .number(1))
        XCTAssertEqual(out.metadata["kinds"], .string("url"))
    }

    func testQRScannerNoCodeFoundIsHonestNotError() async throws {
        // Solid white 64x64 PNG has no QR code.
        let ctx = CIContext()
        let white = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        let cg = try XCTUnwrap(ctx.createCGImage(white, from: white.extent))
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let out = try await run("qr-scanner", ToolInput(slug: "qr-scanner", files: [NamedBytes(name: "blank.png", data: data as Data)]))
        XCTAssertEqual(out.text, "No QR code was found.")
        XCTAssertEqual(out.metadata["count"], .number(0))
        XCTAssertNotNil(out.notice)
    }

    func testQRScannerRejectsNonImage() async throws {
        do {
            _ = try await run("qr-scanner", ToolInput(slug: "qr-scanner", files: [NamedBytes(name: "x.png", data: Data("nope".utf8))]))
            XCTFail("expected invalidInput")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "malformed")
        }
    }

    // MARK: Device-required (all four live-capture slugs)

    func testDeviceRequiredWhenNoInputData() async throws {
        for slug in ["screen-recorder", "voice-recorder", "webcam-photo", "webcam-recorder", "qr-scanner"] {
            do {
                _ = try await run(slug, ToolInput(slug: slug))
                XCTFail("\(slug): expected unsupported")
            } catch let e as EngineError {
                guard case .unsupported(let s, let reason) = e else {
                    XCTFail("\(slug): expected unsupported, got \(e)"); continue
                }
                XCTAssertEqual(s, slug)
                XCTAssertTrue(reason.contains("device surface required"), "\(slug): \(reason)")
            }
        }
    }

    // MARK: Webcam photo

    func testWebcamPhotoProcessesFrameWithCropAndFormat() async throws {
        let png = try qrPNGData("frame", size: 256)
        let out = try await run("webcam-photo", ToolInput(
            slug: "webcam-photo",
            files: [NamedBytes(name: "frame.png", data: png)],
            options: bag(["format": .string("jpeg"), "quality": .number(0.9), "aspect": .string("1:1")])))
        XCTAssertEqual(out.files.count, 1)
        XCTAssertTrue(out.files[0].name.hasSuffix(".jpg"), out.files[0].name)
        XCTAssertEqual(out.files[0].data.prefix(2), Data([0xFF, 0xD8])) // JPEG SOI
        XCTAssertEqual(out.preview?.kind, .image)
        XCTAssertEqual(out.metadata["format"], .string("jpeg"))
        let w = out.metadata["width"]; let h = out.metadata["height"]
        guard case .number(let wn) = w, case .number(let hn) = h else { XCTFail("missing dims"); return }
        XCTAssertEqual(wn, hn, accuracy: 1.5)
    }

    func testWebcamPhotoRejectsWebPFormat() async throws {
        let png = try qrPNGData("frame", size: 128)
        do {
            _ = try await run("webcam-photo", ToolInput(slug: "webcam-photo", files: [NamedBytes(name: "f.png", data: png)], options: bag(["format": .string("webp")])))
            XCTFail("expected unsupported")
        } catch let e as EngineError {
            XCTAssertEqual(e.code, "unsupported")
        }
    }

    // MARK: Audio fixtures

    private func wavData(seconds: Double = 1.0, sampleRate: Int = 44100, amplitude: Double = 0.5, frequency: Double = 440) -> Data {
        let frames = Int(seconds * Double(sampleRate))
        var data = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        let byteRate = UInt32(sampleRate * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        u32(UInt32(36 + frames * 2)); data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(sampleRate)); u32(byteRate); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(frames * 2))
        for i in 0..<frames {
            let s = amplitude * sin(2 * Double.pi * frequency * Double(i) / Double(sampleRate))
            u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32767)))
        }
        return data
    }

    func testVoiceRecorderValidatesAndSummarizesWAV() async throws {
        let wav = wavData(seconds: 1.0)
        let out = try await run("voice-recorder", ToolInput(
            slug: "voice-recorder",
            files: [NamedBytes(name: "memo.wav", data: wav, typeIdentifier: "audio/wav")],
            options: bag(["format": .string("wav")])))
        XCTAssertEqual(out.files.count, 1)
        XCTAssertEqual(out.files[0].name, "voice-recording.wav")
        XCTAssertEqual(out.metadata["format"], .string("wav"))
        XCTAssertEqual(out.metadata["duration"], .number(1))
        XCTAssertEqual(out.metadata["processed"], .bool(false))
        guard case .number(let peak) = out.metadata["peakDb"] else { XCTFail("no peakDb"); return }
        // 0.5 amplitude sine peaks near -6 dBFS.
        XCTAssertGreaterThan(peak, -12); XCTAssertLessThan(peak, -1)
        XCTAssertTrue(out.text?.contains("peak") == true)
    }

    func testVoiceRecorderTrimsWAV() async throws {
        let wav = wavData(seconds: 1.0)
        let out = try await run("voice-recorder", ToolInput(
            slug: "voice-recorder",
            files: [NamedBytes(name: "memo.wav", data: wav)],
            options: bag(["format": .string("wav"), "start": .number(0.25), "end": .number(0.75)])))
        XCTAssertEqual(out.metadata["duration"], .number(0.5))
        XCTAssertEqual(out.metadata["processed"], .bool(true))
        XCTAssertGreaterThan(out.files[0].data.count, 1000)
        // Output must decode as audio with ~0.5s duration.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cap-test-\(UUID().uuidString).wav")
        try out.files[0].data.write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let dur = CMTimeGetSeconds(try await asset.load(.duration))
        XCTAssertEqual(dur, 0.5, accuracy: 0.15)
    }

    func testVoiceRecorderRejectsWebMAndInvalidTrim() async throws {
        let wav = wavData(seconds: 0.5)
        do {
            _ = try await run("voice-recorder", ToolInput(slug: "voice-recorder", files: [NamedBytes(name: "m.wav", data: wav)], options: bag(["format": .string("webm")])))
            XCTFail("expected unsupported")
        } catch let e as EngineError { XCTAssertEqual(e.code, "unsupported") }
        do {
            _ = try await run("voice-recorder", ToolInput(slug: "voice-recorder", files: [NamedBytes(name: "m.wav", data: wav)], options: bag(["start": .number(0.4), "end": .number(0.4)])))
            XCTFail("expected malformed")
        } catch let e as EngineError { XCTAssertEqual(e.code, "malformed") }
    }

    // MARK: Video fixtures

    private func videoData(seconds: Double = 1.0, fps: Int = 10, width: Int = 128, height: Int = 96) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cap-src-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 500_000],
        ])
        input.expectsMediaDataInRealTime = false
        XCTAssertTrue(writer.canAdd(input)); writer.add(input)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        XCTAssertTrue(writer.startWriting()); writer.startSession(atSourceTime: .zero)
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
        let frames = Int(seconds * Double(fps))
        for f in 0..<frames {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            var px: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &px)
            let buf = px!
            CVPixelBufferLockBaseAddress(buf, [])
            let base = CVPixelBufferGetBaseAddressOfPlane(buf, 0)!
            let bpr = CVPixelBufferGetBytesPerRow(buf)
            for y in 0..<height {
                let row = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt32.self)
                for x in 0..<width {
                    row[x] = UInt32(0xFF000000 | UInt32((x + f * 4) % 256) << 16 | UInt32(y % 256) << 8 | 128)
                }
            }
            CVPixelBufferUnlockBaseAddress(buf, [])
            let pts = CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))
            XCTAssertTrue(adaptor.append(buf, withPresentationTime: pts))
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "")
        return try Data(contentsOf: url)
    }

    func testWebcamRecorderProcessesSuppliedVideoWithTrim() async throws {
        let mp4 = try videoData(seconds: 1.0)
        let out = try await run("webcam-recorder", ToolInput(
            slug: "webcam-recorder",
            files: [NamedBytes(name: "clip.mp4", data: mp4, typeIdentifier: "video/mp4")],
            options: bag(["format": .string("mp4"), "start": .number(0.2), "end": .number(0.8)])))
        XCTAssertEqual(out.files.count, 1)
        XCTAssertEqual(out.files[0].name, "webcam-recording.mp4")
        XCTAssertEqual(out.metadata["duration"], .number(0.6))
        XCTAssertEqual(out.metadata["width"], .number(128))
        XCTAssertEqual(out.metadata["processed"], .bool(true))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cap-vid-\(UUID().uuidString).mp4")
        try out.files[0].data.write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let dur = CMTimeGetSeconds(try await asset.load(.duration))
        XCTAssertEqual(dur, 0.6, accuracy: 0.25)
        let vTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertFalse(vTracks.isEmpty)
    }

    func testScreenRecorderPassthroughAndWebMRejected() async throws {
        let mp4 = try videoData(seconds: 0.5)
        let out = try await run("screen-recorder", ToolInput(
            slug: "screen-recorder", files: [NamedBytes(name: "s.mp4", data: mp4)]))
        XCTAssertEqual(out.files[0].name, "screen-recording.mp4")
        XCTAssertEqual(out.metadata["processed"], .bool(false))
        XCTAssertEqual(out.metadata["captureSource"], .string("replaykit-own-app-screen"))
        do {
            _ = try await run("screen-recorder", ToolInput(slug: "screen-recorder", files: [NamedBytes(name: "s.mp4", data: mp4)], options: bag(["format": .string("webm")])))
            XCTFail("expected unsupported WebM")
        } catch let e as EngineError { XCTAssertEqual(e.code, "unsupported") }
    }

    // MARK: Limits helpers

    func testMediaLimits() {
        XCTAssertThrowsError(try CaptureLimits.validateDuration(seconds: 1801, slug: "x")) { e in
            XCTAssertEqual((e as? EngineError)?.code, "too-large")
        }
        XCTAssertNoThrow(try CaptureLimits.validateDuration(seconds: 1800, slug: "x"))
        XCTAssertThrowsError(try CaptureLimits.validatePixels(width: 10000, height: 5000, slug: "x")) { e in
            XCTAssertEqual((e as? EngineError)?.code, "too-large")
        }
        XCTAssertThrowsError(try CaptureLimits.validateMediaBytes(500 * 1024 * 1024 + 1, slug: "x")) { e in
            XCTAssertEqual((e as? EngineError)?.code, "too-large")
        }
        XCTAssertThrowsError(try CaptureFormats.chooseVideo(requested: "webm", slug: "s")) { e in
            XCTAssertEqual((e as? EngineError)?.code, "unsupported")
        }
        XCTAssertEqual(try? CaptureFormats.chooseVoice(requested: "", slug: "s"), "wav")
    }
}
