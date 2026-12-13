import Foundation
import AVFoundation
import CoreMedia
import UniformTypeIdentifiers

// MARK: - Asset inspection (headless, file-based)

enum CaptureAsset {
    struct Info {
        var duration: Double
        var hasAudio: Bool
        var hasVideo: Bool
        var width: Int = 0
        var height: Int = 0
        var sampleRate: Double = 0
        var channels: Int = 0
        var sourceExtension: String
    }

    static func tempURL(data: Data, ext: String, slug: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("capture-\(UUID().uuidString).\(ext.isEmpty ? "bin" : ext)")
        do { try data.write(to: url, options: .atomic) }
        catch { throw EngineError.ioFailure(message: "Could not stage input media: \(error.localizedDescription)") }
        return url
    }

    static func inspect(url: URL, ext: String, slug: String) async throws -> Info {
        let asset = AVURLAsset(url: url)
        let duration: Double
        do {
            let d = try await asset.load(.duration)
            duration = CMTimeGetSeconds(d)
        } catch {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file is not a readable media file.")
        }
        if !duration.isFinite || duration <= 0 {
            throw EngineError.invalidInput(slug: slug, message: "The supplied media file has no valid duration.")
        }
        var info = Info(duration: duration, hasAudio: false, hasVideo: false, sourceExtension: ext)
        if let track = try await asset.loadTracks(withMediaType: .audio).first {
            info.hasAudio = true
            if let desc = try await track.load(.formatDescriptions).first {
                let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee
                info.sampleRate = asbd?.mSampleRate ?? 0
                info.channels = Int(asbd?.mChannelsPerFrame ?? 0)
            }
        }
        if let track = try await asset.loadTracks(withMediaType: .video).first {
            info.hasVideo = true
            let size = try await track.load(.naturalSize)
            let t = try await track.load(.preferredTransform)
            let transformed = size.applying(t)
            info.width = Int(abs(transformed.width).rounded())
            info.height = Int(abs(transformed.height).rounded())
        }
        return info
    }

    static func nominalExtension(_ name: String) -> String {
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        if !ext.isEmpty { return ext }
        return "bin"
    }

    /// Peak and RMS levels (dBFS) decoded from the trimmed segment.
    static func levels(url: URL, trim: MediaTrim, slug: String) async throws -> (peakDb: Double, rmsDb: Double) {
        guard let asset = AVURLAsset(url: url) as AVAsset?,
              let track = asset.tracks(withMediaType: .audio).first else {
            return (-120, -120)
        }
        let end = trim.resolvedEnd(duration: CMTimeGetSeconds(asset.duration))
        let range = CMTimeRange(start: CMTime(seconds: trim.start, preferredTimescale: 600),
                                duration: CMTime(seconds: max(0, end - trim.start), preferredTimescale: 600))
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMBitDepthKey: 32,
            AVNumberOfChannelsKey: 1,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return (-120, -120) }
        reader.add(output)
        reader.timeRange = range
        guard reader.startReading() else { return (-120, -120) }
        var peak: Float = 0
        var sumSq = 0.0
        var count = 0
        while let buffer = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(buffer) {
                var ptr: UnsafeMutablePointer<CChar>?
                var len = 0
                if CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr) == noErr, let ptr {
                    let floats = UnsafeRawPointer(ptr).assumingMemoryBound(to: Float.self)
                    for i in 0..<(len / MemoryLayout<Float>.size) {
                        let f = floats[i]
                        let a = abs(f)
                        if a > peak { peak = a }
                        sumSq += Double(f) * Double(f)
                        count += 1
                    }
                }
            }
        }
        func toDb(_ linear: Double) -> Double {
            linear <= 0 ? -120 : capRound2(max(-120, 20 * log10(linear)))
        }
        let rms = count > 0 ? (sumSq / Double(count)).squareRoot() : 0
        return (toDb(Double(peak)), toDb(rms))
    }
}

// MARK: - Transcoding

enum CaptureTranscoder {
    static func transcodeAudio(assetURL: URL, trim: MediaTrim, duration: Double, format: String, slug: String) async throws -> Data {
        let asset = AVURLAsset(url: url(assetURL))
        guard let track = asset.tracks(withMediaType: .audio).first else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file has no audio track.")
        }
        var channels = 1
        var sampleRate = 44100.0
        if let rawDesc = track.formatDescriptions.first,
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(rawDesc as! CMFormatDescription) {
            channels = max(1, Int(asbd.pointee.mChannelsPerFrame))
            if asbd.pointee.mSampleRate > 0 { sampleRate = asbd.pointee.mSampleRate }
        }
        let outExt = format == "m4a" ? "m4a" : "wav"
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("capture-out-\(UUID().uuidString).\(outExt)")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let reader = try AVAssetReader(asset: asset)
        let readSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMBitDepthKey: 32,
            AVNumberOfChannelsKey: channels,
            AVSampleRateKey: sampleRate,
        ]
        let readerOut = AVAssetReaderTrackOutput(track: track, outputSettings: readSettings)
        readerOut.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOut) else {
            throw EngineError.ioFailure(message: "Could not read the audio track.")
        }
        reader.add(readerOut)
        let end = trim.resolvedEnd(duration: duration)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: trim.start, preferredTimescale: 600),
            duration: CMTime(seconds: max(0, end - trim.start), preferredTimescale: 600))

        let fileType: AVFileType = format == "m4a" ? .m4a : .wav
        let writer = try AVAssetWriter(outputURL: outURL, fileType: fileType)
        let writeSettings: [String: Any]
        if format == "m4a" {
            writeSettings = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRatePerChannelKey: 128_000,
            ]
        } else {
            writeSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
        }
        let writerIn = AVAssetWriterInput(mediaType: .audio, outputSettings: writeSettings)
        writerIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(writerIn) else {
            throw EngineError.ioFailure(message: "Could not encode processed audio.")
        }
        writer.add(writerIn)

        guard reader.startReading(), writer.startWriting() else {
            throw EngineError.ioFailure(message: "Audio processing failed to start.")
        }
        writer.startSession(atSourceTime: .zero)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            writerIn.requestMediaDataWhenReady(on: DispatchQueue(label: "capture.audio")) {
                let start = CMTime(seconds: trim.start, preferredTimescale: 600)
                while writerIn.isReadyForMoreMediaData {
                    if let buffer = readerOut.copyNextSampleBuffer() {
                        CMSampleBufferSetOutputPresentationTimeStamp(buffer, newValue: CMSampleBufferGetPresentationTimeStamp(buffer) - start)
                        writerIn.append(buffer)
                    } else {
                        writerIn.markAsFinished()
                        writer.finishWriting {
                            cont.resume()
                        }
                        return
                    }
                }
            }
        }
        if writer.status == .failed {
            throw EngineError.ioFailure(message: "Audio processing failed: \(writer.error?.localizedDescription ?? "unknown")")
        }
        return try Data(contentsOf: outURL)
    }

    static func url(_ u: URL) -> URL { u }

    static func transcodeVideo(assetURL: URL, trim: MediaTrim, duration: Double, format: String, quality: String, slug: String) async throws -> Data {
        let asset = AVURLAsset(url: assetURL)
        guard let vTrack = asset.tracks(withMediaType: .video).first else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file has no video track.")
        }
        let outExt = format
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("capture-out-\(UUID().uuidString).\(outExt)")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let end = trim.resolvedEnd(duration: duration)
        let range = CMTimeRange(
            start: CMTime(seconds: trim.start, preferredTimescale: 600),
            duration: CMTime(seconds: max(0, end - trim.start), preferredTimescale: 600))

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        let vOut = AVAssetReaderTrackOutput(track: vTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        vOut.alwaysCopiesSampleData = false
        guard reader.canAdd(vOut) else { throw EngineError.ioFailure(message: "Could not read the video track.") }
        reader.add(vOut)

        var aOut: AVAssetReaderTrackOutput?
        var aTrack: AVAssetTrack?
        if let at = asset.tracks(withMediaType: .audio).first {
            aTrack = at
            let o = AVAssetReaderTrackOutput(track: at, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMBitDepthKey: 32,
            ])
            o.alwaysCopiesSampleData = false
            if reader.canAdd(o) { aOut = o; reader.add(o) }
        }

        let size = vTrack.naturalSize.applying(vTrack.preferredTransform)
        let w = max(2, Int(abs(size.width).rounded()))
        let h = max(2, Int(abs(size.height).rounded()))
        let bitrate = CaptureFormats.videoBitrate(quality: quality)
        let fileType: AVFileType = format == "mov" ? .mov : .mp4
        let writer = try AVAssetWriter(outputURL: outURL, fileType: fileType)
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: 30,
            ],
        ])
        vIn.expectsMediaDataInRealTime = false
        guard writer.canAdd(vIn) else { throw EngineError.ioFailure(message: "Could not encode processed video.") }
        writer.add(vIn)

        var aIn: AVAssetWriterInput?
        if aOut != nil, let at = aTrack {
            var ch = 1, sr = 44100.0
            if let raw = at.formatDescriptions.first, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(raw as! CMFormatDescription) {
                ch = max(1, Int(asbd.pointee.mChannelsPerFrame)); sr = asbd.pointee.mSampleRate
            }
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sr,
                AVNumberOfChannelsKey: ch, AVEncoderBitRatePerChannelKey: 128_000,
            ])
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) { aIn = input; writer.add(input) }
        }

        guard reader.startReading(), writer.startWriting() else {
            throw EngineError.ioFailure(message: "Video processing failed to start.")
        }
        writer.startSession(atSourceTime: .zero)
        let start = CMTime(seconds: trim.start, preferredTimescale: 600)

        // Pump video and audio sequentially on one queue. Sample buffers are
        // pulled as the writer becomes ready; this is fine for file-to-file
        // work and keeps timestamps monotonic.
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let group = DispatchGroup()
            func pumpVideo() {
                let q = DispatchQueue(label: "capture.video")
                group.enter()
                vIn.requestMediaDataWhenReady(on: q) {
                    while vIn.isReadyForMoreMediaData {
                        if let buffer = vOut.copyNextSampleBuffer() {
                            CMSampleBufferSetOutputPresentationTimeStamp(buffer, newValue: CMSampleBufferGetPresentationTimeStamp(buffer) - start)
                            vIn.append(buffer)
                        } else {
                            vIn.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }
            }
            func pumpAudio() {
                guard let aIn, let aOut else { return }
                let q = DispatchQueue(label: "capture.audio2")
                group.enter()
                aIn.requestMediaDataWhenReady(on: q) {
                    while aIn.isReadyForMoreMediaData {
                        if let buffer = aOut.copyNextSampleBuffer() {
                            CMSampleBufferSetOutputPresentationTimeStamp(buffer, newValue: CMSampleBufferGetPresentationTimeStamp(buffer) - start)
                            aIn.append(buffer)
                        } else {
                            aIn.markAsFinished()
                            group.leave()
                            return
                        }
                    }
                }
            }
            pumpVideo()
            pumpAudio()
            group.notify(queue: DispatchQueue(label: "capture.done")) {
                writer.finishWriting { cont.resume() }
            }
        }
        if writer.status == .failed {
            throw EngineError.ioFailure(message: "Video processing failed: \(writer.error?.localizedDescription ?? "unknown")")
        }
        return try Data(contentsOf: outURL)
    }
}

// MARK: - Voice recorder (provided recording processing)

public struct VoiceRecorderEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        let slug = "voice-recorder"
        guard let file = input.files.first else {
            throw EngineError.unsupported(slug: slug, reason: "device surface required: microphone recording is owned by the microphone surface. Supply a recorded audio file to process.")
        }
        try CaptureLimits.validateMediaBytes(file.data.count, slug: slug)
        let requested = capString(input, "format", "wav")
        let format = try CaptureFormats.chooseVoice(requested: requested, slug: slug)
        let ext = CaptureAsset.nominalExtension(file.name)
        let url = try CaptureAsset.tempURL(data: file.data, ext: ext, slug: slug)
        defer { try? FileManager.default.removeItem(at: url) }

        let info = try await CaptureAsset.inspect(url: url, ext: ext, slug: slug)
        guard info.hasAudio else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file has no audio track.")
        }
        try CaptureLimits.validateDuration(seconds: info.duration, slug: slug)
        let trim = try CaptureTrim.resolve(input: input, slug: slug, duration: info.duration)
        let segment = trim.resolvedEnd(duration: info.duration) - trim.start
        let levels = try await CaptureAsset.levels(url: url, trim: trim, slug: slug)

        let sameContainer = (format == "wav" && ext == "wav") || (format == "m4a" && (ext == "m4a" || ext == "mp4" || ext == "aac"))
        let needsTrim = trim.start > 0 || (trim.end != nil && trim.resolvedEnd(duration: info.duration) < info.duration - 0.001)
        let outData: Data
        let processed: Bool
        if sameContainer && !needsTrim {
            outData = file.data
            processed = false
        } else {
            outData = try await CaptureTranscoder.transcodeAudio(assetURL: url, trim: trim, duration: info.duration, format: format, slug: slug)
            processed = true
        }
        let outName = "voice-recording.\(format)"
        let mime = format == "m4a" ? "audio/mp4" : "audio/wav"
        let summary = "Audio: \(capDurationText(segment))s, \(format.uppercased()), \(outData.count) bytes, peak \(capDurationText(levels.peakDb)) dBFS, RMS \(capDurationText(levels.rmsDb)) dBFS."
        return ToolOutput(
            text: summary,
            preview: PreviewPayload(kind: .audio, data: outData, mime: mime, caption: outName),
            files: [NamedBytes(name: outName, data: outData, typeIdentifier: mime)],
            metadata: [
                "duration": .number(capRound2(segment)),
                "format": .string(format),
                "peakDb": .number(levels.peakDb),
                "rmsDb": .number(levels.rmsDb),
                "sampleRate": .number(info.sampleRate),
                "channels": .number(Double(info.channels)),
                "processed": .bool(processed),
                "source": .string("file"),
            ],
            notice: processed ? nil : "Live microphone recording is owned by the microphone surface; this run processed the supplied recording.")
    }
}

// MARK: - Webcam / screen recorder (provided video processing)

struct VideoRecordingEngine: ToolEngine {
    let slug: String
    let deviceReason: String
    let outputBase: String
    let extraMetadata: [String: MetadataValue]

    func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        if progress.isCancelled { throw EngineError.cancelled }
        guard let file = input.files.first else {
            throw EngineError.unsupported(slug: slug, reason: deviceReason)
        }
        try CaptureLimits.validateMediaBytes(file.data.count, slug: slug)
        let format = try CaptureFormats.chooseVideo(requested: capString(input, "format", "mp4"), slug: slug)
        let quality = capString(input, "quality", "medium")
        let ext = CaptureAsset.nominalExtension(file.name)
        let url = try CaptureAsset.tempURL(data: file.data, ext: ext, slug: slug)
        defer { try? FileManager.default.removeItem(at: url) }

        let info = try await CaptureAsset.inspect(url: url, ext: ext, slug: slug)
        guard info.hasVideo else {
            throw EngineError.invalidInput(slug: slug, message: "The supplied file has no video track.")
        }
        try CaptureLimits.validateDuration(seconds: info.duration, slug: slug)
        let trim = try CaptureTrim.resolve(input: input, slug: slug, duration: info.duration)
        let segment = trim.resolvedEnd(duration: info.duration) - trim.start

        let sameContainer = ext == format
        let needsTrim = trim.start > 0 || (trim.end != nil && trim.resolvedEnd(duration: info.duration) < info.duration - 0.001)
        let outData: Data
        let processed: Bool
        if sameContainer && !needsTrim {
            outData = file.data
            processed = false
        } else {
            outData = try await CaptureTranscoder.transcodeVideo(assetURL: url, trim: trim, duration: info.duration, format: format, quality: quality, slug: slug)
            processed = true
        }
        let outName = "\(outputBase).\(format)"
        let mime = format == "mov" ? "video/quicktime" : "video/mp4"
        let summary = "Video: \(capDurationText(segment))s, \(format.uppercased()), \(info.width)x\(info.height), \(outData.count) bytes."
        var metadata = extraMetadata
        metadata.merge([
            "duration": .number(capRound2(segment)),
            "format": .string(format),
            "width": .number(Double(info.width)),
            "height": .number(Double(info.height)),
            "processed": .bool(processed),
            "source": .string("file"),
        ]) { _, new in new }
        return ToolOutput(
            text: summary,
            preview: PreviewPayload(kind: .video, data: outData, mime: mime, width: info.width, height: info.height, caption: outName),
            files: [NamedBytes(name: outName, data: outData, typeIdentifier: mime)],
            metadata: metadata,
            notice: processed ? nil : "Live capture is owned by the device surface; this run processed the supplied recording.")
    }
}

public struct WebcamRecorderEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        try await VideoRecordingEngine(
            slug: "webcam-recorder",
            deviceReason: "device surface required: camera and microphone recording is owned by the camera surface. Supply a recorded video file to process.",
            outputBase: "webcam-recording",
            extraMetadata: ["captureSource": .string("camera-file")]).run(input, progress: progress)
    }
}

public struct ScreenRecorderEngine: ToolEngine {
    public init() {}
    public func run(_ input: ToolInput, progress: ProgressSink) async throws -> ToolOutput {
        // ReplayKit records this app's screen only; system/other-app audio is
        // not captured. That live capture is surface-owned (S1).
        try await VideoRecordingEngine(
            slug: "screen-recorder",
            deviceReason: "device surface required: ReplayKit screen recording (own-app screen only) is owned by the screen surface. Supply a recorded video file to process.",
            outputBase: "screen-recording",
            extraMetadata: ["captureSource": .string("replaykit-own-app-screen")]).run(input, progress: progress)
    }
}
