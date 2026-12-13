import Foundation
import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import CoreText

// MARK: - Package factory

public enum VideoPackage {
    public static func engines() -> [String: any ToolEngine] {
        let slugs = [
            "gif-maker-media", "mute-video", "video-compress", "video-converter",
            "video-crop", "video-frames", "video-inspector", "video-resize",
            "video-rotate", "video-speed", "video-thumbnails", "video-to-gif", "video-trim",
        ]
        var out: [String: any ToolEngine] = [:]
        for slug in slugs { out[slug] = VideoEngine(slug: slug) }
        return out
    }
}

struct VideoEngine: ToolEngine {
    let slug: String
    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await VideoRunner(slug: slug, input: input, progress: progress).run()
    }
}

// MARK: - Small helpers

enum VideoSupport {
    static let maxBytes = 500 * 1024 * 1024
    static let maxDuration: Double = 30 * 60

    static func invalid(_ slug: String, _ message: String) -> EngineError {
        .invalidInput(slug: slug, message: message)
    }
    static func unsupportedCodec(_ slug: String, _ target: String) -> EngineError {
        .unsupported(slug: slug, reason: "\(target) export is not supported in the native app (codec). Native video exports MP4 (H.264/HEVC) and MOV only.")
    }

    static func fmt(_ value: Double, _ places: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = places
        f.maximumFractionDigits = places
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }
    static func rounded(_ value: Double, _ places: Int) -> Double {
        let m = pow(10.0, Double(places))
        return (value * m).rounded() / m
    }
    static func even(_ value: Double) -> Int {
        let v = Int(max(2, value.rounded()))
        return v % 2 == 0 ? v : max(2, v - 1)
    }
    static func qualityBitrate(_ options: OptionBag, medium: Int = 4_000_000) -> Int {
        if let explicit = options.values["bitrate"]?.doubleValue, explicit > 0 {
            return Int(explicit)
        }
        switch options.string("quality", default: "medium") {
        case "low": return 1_500_000
        case "high": return 12_000_000
        default: return medium
        }
    }
    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v))
    }
    /// `2` rather than `2.0` in file names, matching the web template literals.
    static func numString(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 && abs(v) < 9e15 ? String(Int(v)) : fmt(v, 4).trimmingCharacters(in: CharacterSet(charactersIn: "0")).trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }
    static func fourCC(_ type: OSType) -> String {
        var s = ""
        for shift in [24, 16, 8, 0] {
            let b = UInt8((type >> shift) & 0xff)
            s += (b >= 32 && b < 127) ? String(Character(UnicodeScalar(b))) : "?"
        }
        return s
    }
    static func codecName(_ fourCC: String) -> String {
        switch fourCC {
        case "avc1", "avc3": return "H.264 (\(fourCC))"
        case "hev1", "hvc1": return "HEVC (\(fourCC))"
        case "mp4v": return "MPEG-4 (\(fourCC))"
        case "vp09", "vp9": return "VP9 (\(fourCC))"
        case "av01": return "AV1 (\(fourCC))"
        default: return fourCC
        }
    }
}

extension OptionBag {
    func present(_ key: String) -> Bool { values[key] != nil }
    func optDouble(_ key: String, _ fallback: Double) -> Double {
        values[key]?.doubleValue ?? fallback
    }
}

// MARK: - Workspace and asset loading

struct VideoSourceInfo {
    let asset: AVAsset
    let fileName: String
    let fileBytes: Int
    let duration: Double
    let width: Int          // displayed (preferred transform applied)
    let height: Int
    let naturalWidth: Int
    let naturalHeight: Int
    let transform: CGAffineTransform
    let videoTrack: AVAssetTrack
    let audioTrack: AVAssetTrack?
    let fps: Double
    let codec: String       // fourcc, e.g. avc1
    let codecLabel: String
    let bitrate: Int
    let audioChannels: Int
    let audioSampleRate: Int
    let audioCodec: String
}

final class VideoWorkspace {
    let slug: String
    let directory: URL
    init(slug: String) throws {
        self.slug = slug
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-video-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    func cleanup() { try? FileManager.default.removeItem(at: directory) }
    func inputURL(for file: NamedBytes) throws -> URL {
        // AVAsset refuses extensionless URLs ("Cannot Open"), so keep the
        // source extension (sanitized) on the temp copy.
        let rawExt = (file.name as NSString).pathExtension.lowercased()
        let ext = rawExt.filter { $0.isLetter || $0.isNumber }
        let safeExt = ext.isEmpty ? "mp4" : ext
        let url = directory.appendingPathComponent("input.\(safeExt)")
        try file.data.write(to: url)
        return url
    }
    func outputURL(name: String) -> URL { directory.appendingPathComponent(name) }

    func firstFile(_ input: ToolInput) throws -> NamedBytes {
        guard let file = input.files.first, !file.data.isEmpty else {
            throw VideoSupport.invalid(slug, "Choose a video file.")
        }
        return file
    }

    func load(_ file: NamedBytes) async throws -> VideoSourceInfo {
        if file.data.count > VideoSupport.maxBytes {
            throw EngineError.tooLarge(slug: slug, message: "The video is larger than 500 MB.")
        }
        let url = try inputURL(for: file)
        let asset = AVAsset(url: url)
        let durationTime: CMTime
        do {
            durationTime = try await asset.load(.duration)
        } catch {
            throw VideoSupport.invalid(slug, "This video could not be opened. Try MP4 (H.264) or MOV.")
        }
        let duration = durationTime.seconds
        guard durationTime.isValid, duration.isFinite, duration > 0 else {
            throw VideoSupport.invalid(slug, "The video has no readable duration.")
        }
        if duration > VideoSupport.maxDuration {
            throw EngineError.tooLarge(slug: slug, message: "The video is longer than 30 minutes.")
        }
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw VideoSupport.invalid(slug, "The video has no video track.")
        }
        let audioTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first

        let natural = (try? await videoTrack.load(.naturalSize)) ?? .zero
        let transform = (try? await videoTrack.load(.preferredTransform)) ?? .identity
        let displayRect = CGRect(origin: .zero, size: natural).applying(transform)
        let width = max(1, Int(abs(displayRect.width).rounded()))
        let height = max(1, Int(abs(displayRect.height).rounded()))

        let fps = (try? await videoTrack.load(.nominalFrameRate)) ?? 0
        var codec = "unknown"
        if let desc = (try? await videoTrack.load(.formatDescriptions))?.first {
            codec = VideoSupport.fourCC(CMFormatDescriptionGetMediaSubType(desc))
        }
        var bitrate = Int((try? await videoTrack.load(.estimatedDataRate)) ?? 0)
        if bitrate <= 0, duration > 0 {
            bitrate = Int(Double(file.data.count) * 8 / duration)
        }
        var audioChannels = 0
        var audioRate = 0
        var audioCodec = "none"
        if let audioTrack,
           let desc = (try? await audioTrack.load(.formatDescriptions))?.first {
            audioCodec = VideoSupport.fourCC(CMFormatDescriptionGetMediaSubType(desc))
            if let fp = CMAudioFormatDescriptionGetStreamBasicDescription(desc) {
                audioChannels = Int(fp.pointee.mChannelsPerFrame)
                audioRate = Int(fp.pointee.mSampleRate)
            }
        }
        return VideoSourceInfo(
            asset: asset, fileName: file.name, fileBytes: file.data.count,
            duration: duration, width: width, height: height,
            naturalWidth: max(1, Int(natural.width.rounded())), naturalHeight: max(1, Int(natural.height.rounded())),
            transform: transform,
            videoTrack: videoTrack, audioTrack: audioTrack,
            fps: Double(fps), codec: codec, codecLabel: VideoSupport.codecName(codec),
            bitrate: bitrate, audioChannels: audioChannels, audioSampleRate: audioRate,
            audioCodec: audioCodec)
    }
}

// MARK: - Output format selection

struct VideoOutputFormat {
    let ext: String       // mp4 | mov
    let mime: String
    let fileType: AVFileType
    let container: String // mp4 | mov
}

enum VideoFormatSelection {
    /// Explicit format/mimeType wins. WebM is unsupported(codec) natively.
    /// `defaultIsWebM` is used by video-converter, whose web default is WebM.
    static func select(slug: String, options: OptionBag, defaultIsWebM: Bool = false) throws -> VideoOutputFormat {
        let format = options.string("format", default: "").lowercased()
        let mime = options.string("mimeType", default: "").lowercased()
        let target = mime.isEmpty ? format : mime
        if target.contains("webm") {
            throw VideoSupport.unsupportedCodec(slug, "WebM")
        }
        if target.contains("mov") || target.contains("quicktime") {
            return VideoOutputFormat(ext: "mov", mime: "video/quicktime", fileType: .mov, container: "mov")
        }
        if target.contains("mp4") {
            return VideoOutputFormat(ext: "mp4", mime: "video/mp4", fileType: .mp4, container: "mp4")
        }
        if !target.isEmpty {
            throw VideoSupport.unsupportedCodec(slug, target)
        }
        if defaultIsWebM {
            throw VideoSupport.unsupportedCodec(slug, "WebM")
        }
        return VideoOutputFormat(ext: "mp4", mime: "video/mp4", fileType: .mp4, container: "mp4")
    }
}

// MARK: - Frame extraction

enum FrameExtractor {
    static func frame(at seconds: Double, in asset: AVAsset, slug: String) throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        do {
            return try generator.copyCGImage(at: time, actualTime: nil)
        } catch {
            generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
            do {
                return try generator.copyCGImage(at: time, actualTime: nil)
            } catch {
                throw VideoSupport.invalid(slug, "Video frame extraction failed at \(VideoSupport.fmt(seconds, 2)) s.")
            }
        }
    }
    static func pngData(_ image: CGImage, slug: String) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw EngineError.ioFailure(message: "PNG encoding is not available.")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw EngineError.ioFailure(message: "PNG encoding failed.")
        }
        return Data(data)
    }
}

// MARK: - GIF encoding (CGImageDestination; UTType.gif, not "public.gif")

enum GifEncoder {
    static func encode(frames: [CGImage], delaySeconds: Double, loopCount: Int, slug: String,
                       progress: ProgressSink, progressRange: ClosedRange<Double>) async throws -> Data {
        guard !frames.isEmpty else {
            throw VideoSupport.invalid(slug, "Add at least one frame.")
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw VideoSupport.unsupportedCodec(slug, "GIF")
        }
        let loopProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: max(0.01, delaySeconds),
                kCGImagePropertyGIFLoopCount: loopCount,
            ]
        ]
        for (index, frame) in frames.enumerated() {
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            CGImageDestinationAddImage(dest, frame, loopProps as CFDictionary)
            let span = progressRange.upperBound - progressRange.lowerBound
            await progress.report(progressRange.lowerBound + span * Double(index + 1) / Double(frames.count), "Encoding GIF frames")
        }
        guard CGImageDestinationFinalize(dest), data.count > 0 else {
            throw EngineError.ioFailure(message: "GIF encoding failed.")
        }
        let result = Data(data)
        guard result.prefix(3) == Data("GIF".utf8),
              let source = CGImageSourceCreateWithData(result as CFData, nil),
              CGImageSourceGetCount(source) == frames.count else {
            throw EngineError.ioFailure(message: "GIF encoding failed.")
        }
        return result
    }

    static func resized(_ image: CGImage, width: Int, height: Int, background: CGColor) -> CGImage {
        let w = max(1, width), h = max(1, height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let scale = min(CGFloat(w) / iw, CGFloat(h) / ih)
        let dw = iw * scale, dh = ih * scale
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: (CGFloat(w) - dw) / 2, y: (CGFloat(h) - dh) / 2, width: dw, height: dh))
        ctx.restoreGState()
        return ctx.makeImage() ?? image
    }

    static func color(fromHex value: String, fallback: CGColor) -> CGColor {
        var hex = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let v = UInt64(hex, radix: 16) else { return fallback }
        return CGColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                       blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}

// MARK: - Stored ZIP (frames export; no compression dependency)

enum StoredZip {
    static func build(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data()
        var centrals: [(name: [UInt8], crc: UInt32, size: UInt32, offset: UInt32)] = []
        for file in files {
            let name = Array(file.name.utf8)
            let crc = crc32(file.data)
            let offset = UInt32(out.count)
            appendLE(&out, 0x04034b50, 4)               // local header
            appendLE(&out, 20, 2)                        // version needed
            appendLE(&out, 0x0800, 2)                    // UTF-8 names
            appendLE(&out, 0, 2)                         // stored
            appendLE(&out, 0, 2); appendLE(&out, 0, 2)   // time/date
            appendLE(&out, crc, 4)
            appendLE(&out, UInt32(file.data.count), 4)
            appendLE(&out, UInt32(file.data.count), 4)
            appendLE(&out, UInt32(name.count), 2)
            appendLE(&out, 0, 2)
            out.append(contentsOf: name)
            out.append(file.data)
            centrals.append((name, crc, UInt32(file.data.count), offset))
        }
        let directoryStart = UInt32(out.count)
        for c in centrals {
            appendLE(&out, 0x02014b50, 4)
            appendLE(&out, 20, 2); appendLE(&out, 20, 2); appendLE(&out, 0x0800, 2)
            appendLE(&out, 0, 2); appendLE(&out, 0, 2); appendLE(&out, 0, 2)
            appendLE(&out, c.crc, 4)
            appendLE(&out, c.size, 4); appendLE(&out, c.size, 4)
            appendLE(&out, UInt32(c.name.count), 2)
            appendLE(&out, 0, 2); appendLE(&out, 0, 2); appendLE(&out, 0, 2); appendLE(&out, 0, 2)
            appendLE(&out, 0, 4); appendLE(&out, c.offset, 4)
            out.append(contentsOf: c.name)
        }
        appendLE(&out, 0x06054b50, 4)
        appendLE(&out, 0, 2); appendLE(&out, 0, 2)
        appendLE(&out, UInt32(centrals.count), 2); appendLE(&out, UInt32(centrals.count), 2)
        appendLE(&out, UInt32(out.count) - directoryStart, 4)
        appendLE(&out, directoryStart, 4)
        appendLE(&out, 0, 2)
        return out
    }
    private static func appendLE(_ data: inout Data, _ value: UInt32, _ bytes: Int) {
        for i in 0..<bytes { data.append(UInt8((value >> (8 * i)) & 0xff)) }
    }
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (0xedb8_8320 & (0 &- (crc & 1))) }
        }
        return crc ^ 0xffff_ffff
    }
}

// MARK: - Transcode pipeline

struct TranscodeRequest {
    var start: Double = 0
    var end: Double = .infinity
    var cropX: Double = 0        // fraction of source width
    var cropY: Double = 0        // fraction of source height
    var cropW: Double = 1        // fraction
    var cropH: Double = 1        // fraction
    var outWidth: Int = 0        // set by caller
    var outHeight: Int = 0
    var rotate: Double = 0       // clockwise degrees in displayed space
    var flipH: Bool = false
    var flipV: Bool = false
    var speed: Double = 1
    var maxFPS: Double = 0       // 0 = no cap
    var keepAudio: Bool = true
    var bitrate: Int = 4_000_000
    var format: VideoOutputFormat
}

extension VideoWorkspace {
    func transcode(source: VideoSourceInfo, request: TranscodeRequest, inputURL: URL,
                   progress: ProgressSink) async throws -> (data: Data, frames: Int) {
        let slug = self.slug
        let duration = source.duration
        let start = VideoSupport.clamp(request.start, 0, max(0, duration - 0.01))
        let end = VideoSupport.clamp(request.end.isFinite ? request.end : duration, start + 0.01, duration)
        let span = max(0.01, end - start)
        let speed = VideoSupport.clamp(request.speed, 0.25, 4)
        let outW = max(2, request.outWidth), outH = max(2, request.outHeight)

        let asset = AVAsset(url: inputURL)
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw VideoSupport.invalid(slug, "This video could not be opened. Try MP4 (H.264) or MOV.")
        }
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: span, preferredTimescale: 600))

        guard let videoTrack = (try? await asset.loadTracks(withMediaType: .video))?.first else {
            throw VideoSupport.invalid(slug, "The video has no video track.")
        }
        let videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [(kCVPixelBufferPixelFormatTypeKey as String): kCVPixelFormatType_32BGRA])
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw EngineError.ioFailure(message: "Video reading is not available.") }
        reader.add(videoOutput)

        let keepAudio = request.keepAudio && speed == 1 && source.audioTrack != nil && source.audioChannels > 0
        var audioOutput: AVAssetReaderTrackOutput?
        if keepAudio, let audioTrack = source.audioTrack {
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: source.audioSampleRate > 0 ? source.audioSampleRate : 44100,
                AVNumberOfChannelsKey: source.audioChannels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: settings)
            if reader.canAdd(output) {
                reader.add(output)
                audioOutput = output
            }
        }

        let outURL = outputURL(name: "output.\(request.format.ext)")
        try? FileManager.default.removeItem(at: outURL)
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outURL, fileType: request.format.fileType)
        } catch {
            throw EngineError.ioFailure(message: "Video export could not start.")
        }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: request.bitrate,
                AVVideoExpectedSourceFrameRateKey: Int(max(1, source.fps > 0 ? source.fps : 30)),
                AVVideoMaxKeyFrameIntervalKey: 30,
            ],
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw EngineError.ioFailure(message: "H.264 encoding is not available at \(outW)×\(outH).")
        }
        writer.add(videoInput)
        var audioInput: AVAssetWriterInput?
        if keepAudio, audioOutput != nil {
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: source.audioSampleRate > 0 ? source.audioSampleRate : 44100,
                AVNumberOfChannelsKey: source.audioChannels,
                AVEncoderBitRateKey: 128_000,
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = false
            if writer.canApply(outputSettings: settings, forMediaType: .audio) {
                writer.add(input)
                audioInput = input
            }
        }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            (kCVPixelBufferPixelFormatTypeKey as String): kCVPixelFormatType_32BGRA,
            (kCVPixelBufferWidthKey as String): outW,
            (kCVPixelBufferHeightKey as String): outH,
        ])

        guard reader.startReading(), writer.startWriting() else {
            throw EngineError.ioFailure(message: reader.error?.localizedDescription ?? writer.error?.localizedDescription ?? "Video export could not start.")
        }
        writer.startSession(atSourceTime: .zero)

        let ciContext = CIContext(options: [.cacheIntermediates: false])
        // Display space: the track's preferred transform is applied before
        // crop, so portrait phone video is not squashed into a landscape frame.
        let frameW = Double(max(1, source.width)), frameH = Double(max(1, source.height))
        let cropRect = CGRect(x: request.cropX * frameW, y: request.cropY * frameH,
                              width: max(1, request.cropW * frameW), height: max(1, request.cropH * frameH))
        let swap = Int(request.rotate.rounded()) % 180 != 0
        let rotatedW = swap ? cropRect.height : cropRect.width
        let rotatedH = swap ? cropRect.width : cropRect.height

        func render(_ srcBuffer: CVPixelBuffer) -> CVPixelBuffer? {
            guard let pool = adaptor.pixelBufferPool else { return nil }
            var dest: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &dest) == kCVReturnSuccess, let dest else { return nil }
            var ci = CIImage(cvPixelBuffer: srcBuffer)
            if source.transform != .identity {
                ci = ci.transformed(by: source.transform)
                ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
            }
            // CI space is bottom-up; cropY is top-down in the displayed frame.
            let ciH = Double(ci.extent.height)
            let ciCrop = CGRect(x: cropRect.minX, y: ciH - cropRect.minY - cropRect.height,
                                width: cropRect.width, height: cropRect.height)
            ci = ci.cropped(to: ciCrop)
            var t = CGAffineTransform(translationX: -cropRect.width / 2, y: -cropRect.height / 2)
            // Canvas order: rotate first, then flip in the rotated frame.
            if request.rotate != 0 {
                t = t.concatenating(CGAffineTransform(rotationAngle: -request.rotate * .pi / 180))
            }
            if request.flipH || request.flipV {
                t = t.concatenating(CGAffineTransform(scaleX: request.flipH ? -1 : 1, y: request.flipV ? -1 : 1))
            }
            t = t.concatenating(CGAffineTransform(translationX: rotatedW / 2, y: rotatedH / 2))
            ci = ci.transformed(by: t)
            if ci.extent.minX != 0 || ci.extent.minY != 0 {
                ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
            }
            ci = ci.transformed(by: CGAffineTransform(scaleX: CGFloat(outW) / max(1, rotatedW),
                                                      y: CGFloat(outH) / max(1, rotatedH)))
            ci = ci.cropped(to: CGRect(x: 0, y: 0, width: outW, height: outH))
            ciContext.render(ci, to: dest)
            return dest
        }

        func adjustedAudio(_ sample: CMSampleBuffer, base: CMTime) -> CMSampleBuffer? {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            let duration = CMSampleBufferGetDuration(sample)
            let adjusted = CMTimeMaximum(.zero, CMTimeSubtract(pts, base))
            var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: adjusted, decodeTimeStamp: adjusted)
            var copy: CMSampleBuffer?
            let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy)
            return status == noErr ? copy : sample
        }

        func waitReady(_ input: AVAssetWriterInput) async throws {
            while !input.isReadyForMoreMediaData {
                if progress.isCancelled || Task.isCancelled {
                    reader.cancelReading(); writer.cancelWriting()
                    throw EngineError.cancelled
                }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
        }

        var baseTime: CMTime?
        var pendingAudio: CMSampleBuffer?
        var lastAudioTime: CMTime = .zero
        var framesWritten = 0
        var nextFrameSlot: Double = 0
        let maxFPS = request.maxFPS

        do {
            while let sample = autoreleasepool(invoking: { videoOutput.copyNextSampleBuffer() }) {
                if progress.isCancelled || Task.isCancelled {
                    reader.cancelReading(); writer.cancelWriting()
                    throw EngineError.cancelled
                }
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                if baseTime == nil { baseTime = pts }
                let base = baseTime!
                let elapsed = CMTimeGetSeconds(CMTimeSubtract(pts, base))
                if elapsed < -0.001 { continue }
                if maxFPS > 0 {
                    if elapsed < nextFrameSlot - 0.0001 { continue }
                    nextFrameSlot = elapsed + 1.0 / maxFPS
                }
                try await waitReady(videoInput)
                guard let dest = render(pixelBuffer) else {
                    throw EngineError.ioFailure(message: "Video frame rendering failed.")
                }
                let outPts = CMTimeMultiplyByFloat64(CMTimeSubtract(pts, base), multiplier: 1.0 / speed)
                guard adaptor.append(dest, withPresentationTime: outPts) else {
                    throw EngineError.ioFailure(message: writer.error?.localizedDescription ?? "Video frame export failed.")
                }
                framesWritten += 1
                await progress.report(min(0.98, max(0, elapsed / span) * 0.9), "Encoding video")

                if let audioOutput, let audioInput {
                    if pendingAudio == nil { pendingAudio = audioOutput.copyNextSampleBuffer() }
                    while let audio = pendingAudio {
                        let audioPts = CMSampleBufferGetPresentationTimeStamp(audio)
                        if CMTimeCompare(audioPts, pts) == 1 { break }
                        if let adjusted = adjustedAudio(audio, base: base) {
                            let adjPts = CMSampleBufferGetPresentationTimeStamp(adjusted)
                            if CMTimeCompare(adjPts, lastAudioTime) == 1 || framesWritten == 1 {
                                try await waitReady(audioInput)
                                if audioInput.append(adjusted) { lastAudioTime = adjPts }
                            }
                        }
                        pendingAudio = audioOutput.copyNextSampleBuffer()
                        if progress.isCancelled || Task.isCancelled {
                            reader.cancelReading(); writer.cancelWriting()
                            throw EngineError.cancelled
                        }
                    }
                }
            }
            if let audioOutput, let audioInput, let base = baseTime {
                if pendingAudio == nil { pendingAudio = audioOutput.copyNextSampleBuffer() }
                while let audio = pendingAudio {
                    if let adjusted = adjustedAudio(audio, base: base) {
                        let adjPts = CMSampleBufferGetPresentationTimeStamp(adjusted)
                        if CMTimeCompare(adjPts, lastAudioTime) == 1 {
                            try await waitReady(audioInput)
                            if audioInput.append(adjusted) { lastAudioTime = adjPts }
                        }
                    }
                    pendingAudio = audioOutput.copyNextSampleBuffer()
                }
            }
        } catch let error as EngineError {
            throw error
        }
        if reader.status == .failed {
            writer.cancelWriting()
            throw EngineError.ioFailure(message: reader.error?.localizedDescription ?? "Video reading failed.")
        }
        guard framesWritten > 0 else {
            writer.cancelWriting()
            throw VideoSupport.invalid(slug, "The video has no readable frames.")
        }
        videoInput.markAsFinished()
        audioInput?.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            throw EngineError.ioFailure(message: writer.error?.localizedDescription ?? "Video export failed.")
        }
        await progress.report(1, "Done")
        let data = try Data(contentsOf: outURL)
        guard !data.isEmpty else { throw EngineError.ioFailure(message: "Video export produced no data.") }
        return (data, framesWritten)
    }
}
