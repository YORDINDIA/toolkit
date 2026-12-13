import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import CoreText

struct VideoRunner {
    let slug: String
    let input: ToolInput
    let progress: ProgressSink
    var options: OptionBag { input.options }

    func run() async throws -> ToolOutput {
        if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
        switch slug {
        case "video-inspector": return try await inspector()
        case "video-frames": return try await frames()
        case "video-thumbnails": return try await thumbnails()
        case "gif-maker-media": return try await gifFromImages()
        case "video-to-gif": return try await gifFromVideo()
        case "video-trim": return try await trim()
        case "mute-video": return try await mute()
        case "video-compress": return try await compress()
        case "video-resize": return try await resize()
        case "video-crop": return try await crop()
        case "video-rotate": return try await rotate()
        case "video-speed": return try await speed()
        case "video-converter": return try await converter()
        default: throw EngineError.unsupported(slug: slug, reason: "This tool is not available in the native app yet.")
        }
    }

    // MARK: Shared edit scaffolding

    /// Runs a transcode and builds the standard video output.
    func editOutput(
        source: VideoSourceInfo, workspace: VideoWorkspace, inputURL: URL,
        fileBase: String, request: TranscodeRequest,
        extraMetadata: [String: MetadataValue], textLines: [(String, String)],
        notice: String? = nil
    ) async throws -> ToolOutput {
        let (data, frameCount) = try await workspace.transcode(
            source: source, request: request, inputURL: inputURL, progress: progress)
        let name = "\(fileBase).\(request.format.ext)"
        var metadata = extraMetadata
        metadata["container"] = .string(request.format.container)
        metadata["codec"] = .string("H.264 (avc1)")
        metadata["bytes"] = .number(Double(data.count))
        metadata["width"] = .number(Double(request.outWidth))
        metadata["height"] = .number(Double(request.outHeight))
        metadata["frames"] = .number(Double(frameCount))
        var text = "\(name)\n"
        for (label, value) in textLines { text += "\(label): \(value)\n" }
        text += "Width: \(request.outWidth)\nHeight: \(request.outHeight)\n"
        text += "Container: \(request.format.container)\nCodec: H.264 (avc1)\nBytes: \(data.count)"
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .video, data: data, mime: request.format.mime,
                                    width: request.outWidth, height: request.outHeight),
            files: [NamedBytes(name: name, data: data, typeIdentifier: request.format.mime)],
            metadata: metadata, notice: notice)
    }

    func baseRequest(format: VideoOutputFormat, source: VideoSourceInfo, mediumBitrate: Int = 4_000_000) -> TranscodeRequest {
        TranscodeRequest(outWidth: source.width, outHeight: source.height,
                         bitrate: VideoSupport.qualityBitrate(options, medium: mediumBitrate), format: format)
    }

    /// Web default start/end handling: explicit options only narrow the range.
    func range(source: VideoSourceInfo) -> (start: Double, end: Double) {
        let start = options.present("start") ? max(0, options.optDouble("start", 0)) : 0
        let end = options.present("end") ? options.optDouble("end", source.duration) : source.duration
        return (start, end)
    }

    // MARK: Inspector

    func inspector() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let source = try await workspace.load(file)

        let requestedAt = options.present("at") ? options.optDouble("at", 0)
            : (options.present("start") ? options.optDouble("start", 0) : min(1, source.duration / 2))
        let previewAt = VideoSupport.clamp(requestedAt, 0, max(0, source.duration - 0.01))

        await progress.report(0.4, "Reading video")
        let image = try FrameExtractor.frame(at: previewAt, in: source.asset, slug: slug)
        let png = try FrameExtractor.pngData(image, slug: slug)
        await progress.report(1, "Done")

        var trackParts = ["video: \(source.codecLabel) \(source.width)×\(source.height)"]
        if source.fps > 0 {
            trackParts[0] += " @ \(VideoSupport.fmt(source.fps, 2)) fps"
        }
        if source.audioTrack != nil {
            trackParts.append("audio: \(VideoSupport.codecName(source.audioCodec)) \(source.audioChannels) ch \(source.audioSampleRate) Hz")
        }
        let hasH264 = source.codec == "avc1" || source.codec == "avc3"
        let aspect = VideoSupport.rounded(Double(source.width) / Double(max(1, source.height)), 6)
        let text = """
        \(file.name)
        Duration: \(VideoSupport.fmt(source.duration, 3)) s
        Resolution: \(source.width)×\(source.height)
        Size: \(file.data.count) bytes
        Codec: \(source.codecLabel)
        Frame rate: \(source.fps > 0 ? VideoSupport.fmt(source.fps, 2) + " fps" : "not available")
        Bitrate: \(source.bitrate) bps
        Tracks: \(trackParts.joined(separator: ", "))
        Preview at: \(VideoSupport.fmt(previewAt, 2)) s
        WebM VP9: no · MP4 H.264: yes
        """
        var metadata: [String: MetadataValue] = [
            "name": .string(file.name),
            "type": .string(file.typeIdentifier ?? "unknown"),
            "bytes": .number(Double(file.data.count)),
            "duration": .number(VideoSupport.rounded(source.duration, 4)),
            "durationSeconds": .number(VideoSupport.rounded(source.duration, 4)),
            "width": .number(Double(source.width)),
            "height": .number(Double(source.height)),
            "aspectRatio": .number(aspect),
            "codec": .string(source.codecLabel),
            "codecFourCC": .string(source.codec),
            "tracks": .string(trackParts.joined(separator: ", ")),
            "bitrate": .number(Double(source.bitrate)),
            "previewAt": .number(VideoSupport.rounded(previewAt, 3)),
            "hasAudio": .bool(source.audioTrack != nil),
            "audioChannels": .number(Double(source.audioChannels)),
            "audioSampleRate": .number(Double(source.audioSampleRate)),
            "mp4H264": .bool(true),
            "webmVP9": .bool(false),
        ]
        if source.fps > 0 { metadata["fps"] = .number(source.fps) }
        _ = hasH264
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .video, data: png, mime: "image/png",
                                    width: image.width, height: image.height,
                                    caption: "Frame at \(VideoSupport.fmt(previewAt, 2)) s"),
            files: [], metadata: metadata)
    }

    // MARK: Frames

    func frames() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let source = try await workspace.load(file)

        let mode = options.string("mode", default: "interval")
        let times: [Double]
        if mode == "times" || options.present("times") {
            times = options.string("times", default: "0,1,2")
                .split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? .nan }
                .filter { $0.isFinite }
        } else {
            let count = Int(VideoSupport.clamp(options.optDouble("count", 10).rounded(), 1, 200))
            let start = options.optDouble("start", 0)
            let interval = options.present("interval") ? options.optDouble("interval", 1) : 1
            times = (0..<count).map { start + Double($0) * interval }
        }
        let bounded = times.filter { $0 >= 0 && $0 <= source.duration }.prefix(200).map { $0 }
        guard !bounded.isEmpty else {
            throw VideoSupport.invalid(slug, "No requested times fall inside the video duration.")
        }
        var entries: [(name: String, data: Data)] = []
        for (index, time) in bounded.enumerated() {
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            let image = try FrameExtractor.frame(at: min(time, max(0, source.duration - 0.01)), in: source.asset, slug: slug)
            let png = try FrameExtractor.pngData(image, slug: slug)
            let name = "frame-\(String(format: "%03d", index + 1))-\(VideoSupport.fmt(time, 2))s.png"
            entries.append((name, png))
            await progress.report(Double(index + 1) / Double(bounded.count), "Frame \(index + 1)/\(bounded.count)")
        }
        let first = entries[0]
        var files: [NamedBytes] = []
        if entries.count == 1 {
            files = [NamedBytes(name: first.name, data: first.data, typeIdentifier: "image/png")]
        } else {
            files = [
                NamedBytes(name: "video-frames.zip", data: StoredZip.build(entries), typeIdentifier: "public.zip"),
                NamedBytes(name: first.name, data: first.data, typeIdentifier: "image/png"),
            ]
        }
        let text = """
        Frames: \(bounded.count)
        Times: \(bounded.map { VideoSupport.fmt($0, 2) }.joined(separator: ", "))
        Width: \(source.width)
        Height: \(source.height)
        """
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .image, data: first.data, mime: "image/png",
                                    width: source.width, height: source.height,
                                    caption: "\(bounded.count) extracted frames"),
            files: files,
            metadata: [
                "frames": .number(Double(bounded.count)),
                "times": .string(bounded.map { VideoSupport.fmt(VideoSupport.rounded($0, 4), 4) }.joined(separator: ",")),
                "width": .number(Double(source.width)),
                "height": .number(Double(source.height)),
            ])
    }

    // MARK: Thumbnails

    func thumbnails() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let source = try await workspace.load(file)

        let count = Int(VideoSupport.clamp(options.optDouble("count", 12).rounded(), 1, 100))
        let columns = Int(VideoSupport.clamp(options.optDouble("columns", 4).rounded(), 1, Double(count)))
        let rows = (count + columns - 1) / columns
        let cellWidth = Int(max(80, options.optDouble("cellWidth", 320)))
        let cellHeight = max(1, Int((Double(cellWidth) * Double(source.height) / Double(max(1, source.width))).rounded()))
        let labelHeight = 24
        let canvasW = cellWidth * columns
        let canvasH = (cellHeight + labelHeight) * rows

        guard let ctx = CGContext(data: nil, width: canvasW, height: canvasH, bitsPerComponent: 8,
                                  bytesPerRow: canvasW * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw EngineError.ioFailure(message: "Thumbnail rendering is not available.")
        }
        ctx.setFillColor(CGColor(red: 0x11 / 255, green: 0x18 / 255, blue: 0x27 / 255, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        let white = CGColor(red: 0xf8 / 255, green: 0xfa / 255, blue: 0xfc / 255, alpha: 1)
        for i in 0..<count {
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            let at = source.duration * (Double(i) + 0.5) / Double(count)
            let image = try FrameExtractor.frame(at: at, in: source.asset, slug: slug)
            let x = (i % columns) * cellWidth
            let bandFromTop = (i / columns) * (cellHeight + labelHeight)
            let cellBottom = canvasH - bandFromTop - cellHeight   // bottom-left origin
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(x), y: CGFloat(cellBottom + cellHeight))
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: cellWidth, height: cellHeight))
            ctx.restoreGState()
            let label = "\(VideoSupport.fmt(at, 1)) s"
            let attrs: [CFString: Any] = [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: white,
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs as [NSAttributedString.Key: Any]) as CFAttributedString)
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: x + 8, y: max(0, cellBottom - 17))
            CTLineDraw(line, ctx)
            await progress.report(Double(i + 1) / Double(count), "Thumbnail \(i + 1)/\(count)")
        }
        guard let grid = ctx.makeImage() else {
            throw EngineError.ioFailure(message: "Thumbnail rendering failed.")
        }
        let png = try FrameExtractor.pngData(grid, slug: slug)
        let text = """
        Thumbnails: \(count)
        Columns: \(columns)
        Rows: \(rows)
        Width: \(canvasW)
        Height: \(canvasH)
        Duration: \(VideoSupport.fmt(source.duration, 3)) s
        """
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .image, data: png, mime: "image/png", width: canvasW, height: canvasH,
                                    caption: "\(count) evenly spaced thumbnails"),
            files: [NamedBytes(name: "video-thumbnails.png", data: png, typeIdentifier: "image/png")],
            metadata: [
                "count": .number(Double(count)),
                "columns": .number(Double(columns)),
                "rows": .number(Double(rows)),
                "cellWidth": .number(Double(cellWidth)),
                "cellHeight": .number(Double(cellHeight)),
                "duration": .number(VideoSupport.rounded(source.duration, 4)),
            ])
    }

    // MARK: GIF from images

    func gifFromImages() async throws -> ToolOutput {
        let files = input.files.filter { !$0.data.isEmpty }
        guard files.count >= 2 else {
            throw VideoSupport.invalid(slug, "Choose at least two images.")
        }
        for file in files where file.data.count > 40 * 1024 * 1024 {
            throw EngineError.tooLarge(slug: slug, message: "An image is larger than 40 MB.")
        }
        let delayMs = max(20, options.optDouble("delay", 200))
        let width = Int(VideoSupport.clamp(options.optDouble("width", 480), 32, 1200))
        let background = GifEncoder.color(fromHex: options.string("background", default: "#ffffff"),
                                          fallback: CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        var images: [CGImage] = []
        for file in files {
            guard let src = CGImageSourceCreateWithData(file.data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw VideoSupport.invalid(slug, "This image could not be opened.")
            }
            images.append(image)
        }
        let height = max(32, Int((Double(width) * Double(images[0].height) / Double(max(1, images[0].width))).rounded()))
        var frames: [CGImage] = []
        for (index, image) in images.enumerated() {
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            frames.append(GifEncoder.resized(image, width: width, height: height, background: background))
            await progress.report(0.6 * Double(index + 1) / Double(images.count), "Image \(index + 1)/\(images.count)")
        }
        let repeatCount = options.present("repeat") ? Int(options.optDouble("repeat", 0)) : 0
        let gif = try await GifEncoder.encode(
            frames: frames, delaySeconds: delayMs / 1000, loopCount: repeatCount, slug: slug,
            progress: progress, progressRange: 0.6...1)
        let text = """
        Frames: \(frames.count)
        Width: \(width)
        Height: \(height)
        Delay: \(VideoSupport.numString(delayMs)) ms
        """
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .image, data: gif, mime: "image/gif", width: width, height: height,
                                    caption: "\(frames.count) images"),
            files: [NamedBytes(name: "images-to.gif", data: gif, typeIdentifier: "image/gif")],
            metadata: [
                "frames": .number(Double(frames.count)),
                "width": .number(Double(width)),
                "height": .number(Double(height)),
                "delayMs": .number(delayMs),
            ])
    }

    // MARK: GIF from video

    func gifFromVideo() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let source = try await workspace.load(file)

        let start = VideoSupport.clamp(options.optDouble("start", 0), 0, max(0, source.duration - 0.01))
        let endDefault = min(source.duration, start + 3)
        let end = VideoSupport.clamp(options.present("end") ? options.optDouble("end", endDefault) : endDefault,
                                     start + 0.05, source.duration)
        let fps = VideoSupport.clamp(options.optDouble("fps", 10), 1, 30)
        let maxFrames = Int(VideoSupport.clamp(options.optDouble("maxFrames", 60).rounded(), 1, 180))
        let width = Int(VideoSupport.clamp(options.optDouble("width", Double(min(480, source.width))), 32, 640))
        let height = max(32, Int((Double(width) * Double(source.height) / Double(max(1, source.width))).rounded()))
        let total = min(maxFrames, max(1, Int(((end - start) * fps).rounded())))
        let delayMs = max(20, ((end - start) / Double(total) * 1000).rounded())

        var frames: [CGImage] = []
        for i in 0..<total {
            if progress.isCancelled || Task.isCancelled { throw EngineError.cancelled }
            let at = start + Double(i) / Double(total) * (end - start)
            let image = try FrameExtractor.frame(at: at, in: source.asset, slug: slug)
            frames.append(GifEncoder.resized(image, width: width, height: height,
                                             background: CGColor(red: 0, green: 0, blue: 0, alpha: 1)))
            await progress.report(0.7 * Double(i + 1) / Double(total), "Frame \(i + 1)/\(total)")
        }
        let repeatCount = options.present("repeat") ? Int(options.optDouble("repeat", 0)) : 0
        let gif = try await GifEncoder.encode(
            frames: frames, delaySeconds: delayMs / 1000, loopCount: repeatCount, slug: slug,
            progress: progress, progressRange: 0.7...1)
        let base = (file.name as NSString).deletingPathExtension
        let name = "\(base.isEmpty ? "video" : base).gif"
        let text = """
        Start: \(VideoSupport.fmt(start, 2)) s
        End: \(VideoSupport.fmt(end, 2)) s
        Frames: \(total)
        Width: \(width)
        Height: \(height)
        Delay: \(VideoSupport.numString(delayMs)) ms
        """
        return ToolOutput(
            text: text,
            preview: PreviewPayload(kind: .image, data: gif, mime: "image/gif", width: width, height: height,
                                    caption: "\(total) frames at \(VideoSupport.numString(fps)) fps"),
            files: [NamedBytes(name: name, data: gif, typeIdentifier: "image/gif")],
            metadata: [
                "start": .number(start),
                "end": .number(end),
                "fps": .number(fps),
                "frames": .number(Double(total)),
                "width": .number(Double(width)),
                "height": .number(Double(height)),
                "delayMs": .number(delayMs),
            ])
    }

    // MARK: Trim

    func trim() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let start = VideoSupport.clamp(options.optDouble("start", 0), 0, max(0, source.duration - 0.01))
        let end = VideoSupport.clamp(options.optDouble("end", source.duration), start + 0.01, source.duration)
        var request = baseRequest(format: format, source: source, mediumBitrate: 5_000_000)
        request.start = start; request.end = end
        request.outWidth = VideoSupport.even(options.optDouble("width", Double(source.width)))
        request.outHeight = VideoSupport.even(options.optDouble("height", Double(source.height)))
        request.maxFPS = options.present("fps") ? VideoSupport.clamp(options.optDouble("fps", 30), 1, 60) : 0
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL, fileBase: "trimmed",
            request: request,
            extraMetadata: [
                "start": .number(start), "end": .number(end),
                "duration": .number(VideoSupport.rounded(end - start, 4)),
            ],
            textLines: [
                ("Start", "\(VideoSupport.fmt(start, 2)) s"),
                ("End", "\(VideoSupport.fmt(end, 2)) s"),
                ("Duration", "\(VideoSupport.fmt(end - start, 3)) s"),
            ])
    }

    // MARK: Mute

    func mute() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.outWidth = VideoSupport.even(options.optDouble("width", Double(source.width)))
        request.outHeight = VideoSupport.even(options.optDouble("height", Double(source.height)))
        request.keepAudio = false
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL, fileBase: "silent",
            request: request,
            extraMetadata: ["muted": .bool(true)],
            textLines: [("Muted", "true")])
    }

    // MARK: Compress

    func compress() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let scale = VideoSupport.clamp(options.optDouble("scale", 0.75), 0.1, 1)
        var request = baseRequest(format: format, source: source, mediumBitrate: 1_500_000)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.outWidth = VideoSupport.even(Double(source.width) * scale)
        request.outHeight = VideoSupport.even(Double(source.height) * scale)
        request.maxFPS = options.present("fps") ? VideoSupport.clamp(options.optDouble("fps", 24), 1, 60) : 0
        let bitrate = request.bitrate
        let inputURL = try workspace.inputURL(for: file)
        // reductionPercent needs the output size, which editOutput reports in
        // metadata.bytes; compute it here by reading the result back.
        let out = try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL, fileBase: "compressed",
            request: request,
            extraMetadata: [
                "originalBytes": .number(Double(file.data.count)),
                "bitrate": .number(Double(bitrate)),
            ],
            textLines: [("Original bytes", "\(file.data.count)"), ("Scale", VideoSupport.fmt(scale, 2))])
        var result = out
        let outputBytes = result.files.first?.data.count ?? 0
        let reduction = VideoSupport.rounded((1 - Double(outputBytes) / Double(max(1, file.data.count))) * 100, 2)
        result.metadata["outputBytes"] = .number(Double(outputBytes))
        result.metadata["reductionPercent"] = .number(reduction)
        result.text = (result.text ?? "") + "\nOutput bytes: \(outputBytes)\nReduction: \(VideoSupport.fmt(reduction, 2))%"
        return result
    }

    // MARK: Resize

    func resize() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let width = options.optDouble("width", Double(source.width) / 2)
        let height = options.optDouble("height", Double(source.height) * width / Double(max(1, source.width)))
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.outWidth = VideoSupport.even(width)
        request.outHeight = VideoSupport.even(height)
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL,
            fileBase: "resized-\(request.outWidth)x\(request.outHeight)",
            request: request, extraMetadata: [:], textLines: [])
    }

    // MARK: Crop

    func crop() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let preset = options.string("preset", default: "1:1")
        let ratios: [String: Double] = ["1:1": 1, "9:16": 9.0 / 16.0, "4:5": 4.0 / 5.0, "16:9": 16.0 / 9.0]
        let ratio = ratios[preset] ?? 1
        let iw = Double(source.width), ih = Double(source.height)
        var cropW = iw, cropH = iw / ratio
        if cropH > ih { cropH = ih; cropW = ih * ratio }
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.cropX = (iw - cropW) / (2 * iw)
        request.cropY = (ih - cropH) / (2 * ih)
        request.cropW = cropW / iw
        request.cropH = cropH / ih
        request.outWidth = VideoSupport.even(options.optDouble("width", cropW))
        request.outHeight = VideoSupport.even(options.optDouble("height", cropH))
        let inputURL = try workspace.inputURL(for: file)
        let fileBase = "crop-\(preset.replacingOccurrences(of: ":", with: "-"))"
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL, fileBase: fileBase,
            request: request,
            extraMetadata: [
                "preset": .string(preset),
                "ratio": .number(ratio),
                "cropX": .number(request.cropX),
                "cropY": .number(request.cropY),
                "cropWidth": .number(cropW),
                "cropHeight": .number(cropH),
            ],
            textLines: [("Preset", preset), ("Ratio", VideoSupport.fmt(ratio, 4))])
    }

    // MARK: Rotate / flip

    func rotate() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let rawAngle = options.optDouble("angle", 90)
        let normalized = ((Int((rawAngle / 90).rounded()) * 90) % 360 + 360) % 360
        let flipH = options.bool("flipH", default: false)
        let flipV = options.bool("flipV", default: false)
        let swap = normalized == 90 || normalized == 270
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.rotate = Double(normalized)
        request.flipH = flipH; request.flipV = flipV
        request.outWidth = VideoSupport.even(swap ? Double(source.height) : Double(source.width))
        request.outHeight = VideoSupport.even(swap ? Double(source.width) : Double(source.height))
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL,
            fileBase: "rotated-\(normalized)",
            request: request,
            extraMetadata: [
                "angle": .number(Double(normalized)),
                "flipH": .bool(flipH), "flipV": .bool(flipV),
            ],
            textLines: [
                ("Angle", "\(normalized)"),
                ("Flip horizontal", flipH ? "true" : "false"),
                ("Flip vertical", flipV ? "true" : "false"),
            ])
    }

    // MARK: Speed

    func speed() async throws -> ToolOutput {
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let format = try VideoFormatSelection.select(slug: slug, options: options)
        let source = try await workspace.load(file)
        let speedValue = VideoSupport.clamp(options.optDouble("speed", 1.5), 0.25, 4)
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.speed = speedValue
        request.outWidth = VideoSupport.even(options.optDouble("width", Double(source.width)))
        request.outHeight = VideoSupport.even(options.optDouble("height", Double(source.height)))
        request.maxFPS = options.present("fps") ? VideoSupport.clamp(options.optDouble("fps", 30), 1, 60) : 0
        let keepsAudio = speedValue == 1 && source.audioTrack != nil
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL,
            fileBase: "speed-\(VideoSupport.numString(speedValue))x",
            request: request,
            extraMetadata: [
                "speed": .number(speedValue),
                "audioPitchPreserved": .bool(keepsAudio),
            ],
            textLines: [("Speed", "\(VideoSupport.numString(speedValue))x")],
            notice: speedValue == 1 ? nil : "MP4 output has no soundtrack when the speed changes.")
    }

    // MARK: Converter

    func converter() async throws -> ToolOutput {
        // The web default is WebM. Native exports MP4, so an unset target
        // falls back to MP4 with a notice instead of failing the whole tool.
        let explicitFormat = options.present("format") || options.present("mimeType")
        let format = try VideoFormatSelection.select(slug: slug, options: options, defaultIsWebM: false)
        let workspace = try VideoWorkspace(slug: slug)
        defer { workspace.cleanup() }
        let file = try workspace.firstFile(input)
        let source = try await workspace.load(file)
        var request = baseRequest(format: format, source: source)
        let r = range(source: source)
        request.start = r.start; request.end = r.end
        request.outWidth = VideoSupport.even(options.optDouble("width", Double(source.width)))
        request.outHeight = VideoSupport.even(options.optDouble("height", Double(source.height)))
        let inputURL = try workspace.inputURL(for: file)
        return try await editOutput(
            source: source, workspace: workspace, inputURL: inputURL, fileBase: "converted",
            request: request,
            extraMetadata: ["requestedFormat": .string(format.container)],
            textLines: [("Requested format", format.container)],
            notice: explicitFormat ? nil : "WebM is not available on this device. The video was exported as MP4.")
    }
}
