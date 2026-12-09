import AVFoundation
import AppKit
import Combine
@preconcurrency import FoundationModels
import NaturalLanguage
import QuartzCore
import Speech
@preconcurrency import Translation
import UniformTypeIdentifiers
@preconcurrency import Vision

@MainActor
final class NativeMacTools: NSObject, ObservableObject {
    @Published private(set) var keepAwake = false
    @Published private(set) var dictating = false
    @Published private(set) var translationRequested = false

    private var activity: NSObjectProtocol?
    private var audioEngine: AVAudioEngine?
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var transcriptionTask: SFSpeechRecognitionTask?
    private var speechTask: SFSpeechRecognitionTask?
    private var metadataQuery: NSMetadataQuery?
    private var metadataObserver: NSObjectProtocol?
    private var pendingTranslationText: String?
    private let outputFolderKey = "ToolKit.outputFolder"

    func toggleKeepAwake() {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
            keepAwake = false
            return
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "ToolKit Keep Awake"
        )
        keepAwake = true
    }

    func extractTextFromImage() {
        chooseFile(contentTypes: [.image], title: "Extract Text from Image") { [weak self] url in
            self?.runOCR(url)
        }
    }

    func transcribeAudio() {
        chooseFile(contentTypes: [.audio], title: "Transcribe Audio") { [weak self] url in
            self?.runTranscription(url)
        }
    }

    func cleanUpAudio() {
        chooseFile(contentTypes: [.audio], title: "Clean Up Audio") { [weak self] url in
            self?.runAudioCleanup(url)
        }
    }

    func mergeVideos() {
        chooseFiles(contentTypes: [.movie], title: "Merge Videos") { [weak self] urls in
            guard urls.count >= 2 else { self?.showMessage("Merge Videos", "Select at least two video files."); return }
            self?.runVideoMerge(urls)
        }
    }

    func replaceVideoAudio() {
        chooseFiles(contentTypes: [.movie, .audio], title: "Replace Video Audio") { [weak self] urls in
            guard let video = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .movie) == true }),
                  let audio = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) == true }) else {
                self?.showMessage("Replace Video Audio", "Select one video and one audio file.")
                return
            }
            self?.runAudioReplacement(video: video, audio: audio)
        }
    }

    func burnSubtitles() {
        chooseFiles(contentTypes: [.movie, .plainText], title: "Burn In Subtitles") { [weak self] urls in
            guard let video = urls.first(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .movie) == true }),
                  let subtitles = urls.first(where: { $0.pathExtension.lowercased() == "srt" }) else {
                self?.showMessage("Burn In Subtitles", "Select one video and one SRT subtitle file.")
                return
            }
            self?.runSubtitleBurnIn(video: video, subtitles: subtitles)
        }
    }

    func downloadVideo() {
        let alert = NSAlert()
        alert.messageText = "Download Video"
        alert.informativeText = "The URL is sent to yt-dlp and the source site. The downloaded file is saved in the selected output folder."
        let field = NSTextField(string: "")
        field.placeholderString = "https://…"
        field.frame = NSRect(x: 0, y: 0, width: 380, height: 24)
        let subtitles = NSButton(checkboxWithTitle: "Download and embed available subtitles", target: nil, action: nil)
        let accessory = NSStackView(views: [field, subtitles])
        accessory.orientation = .vertical
        accessory.alignment = .leading
        accessory.spacing = 8
        alert.accessoryView = accessory
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let url = URL(string: field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.host != nil,
              ["http", "https"].contains(url.scheme?.lowercased()) else {
            return
        }
        guard let executable = findExecutable(named: "yt-dlp") else {
            showMessage("Download unavailable", "yt-dlp is not installed. Install yt-dlp and try again.")
            return
        }
        let folder = downloadsFolder()
        let template = folder.appendingPathComponent("%(title)s-%(id)s.%(ext)s").path
        let pipe = Pipe()
        let process = Process()
        process.executableURL = executable
        var arguments = [
            "--no-playlist",
            "--no-overwrites",
            "--restrict-filenames",
        ]
        if subtitles.state == .on {
            arguments += ["--write-subs", "--sub-langs", "all", "--embed-subs"]
        }
        arguments += ["--merge-output-format", "mp4"]
        if let ffmpeg = findExecutable(named: "ffmpeg") {
            arguments += ["--ffmpeg-location", ffmpeg.deletingLastPathComponent().path]
        }
        arguments += ["-o", template, url.absoluteString]
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { [weak self] process in
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let status = process.terminationStatus
            DispatchQueue.main.async {
                if status == 0 {
                    self?.showMessage("Download complete", "The video was saved in \(self?.downloadsFolder().path ?? "the selected output folder").")
                } else {
                    let detail = output.split(whereSeparator: { $0.isNewline }).last.map(String.init) ?? "yt-dlp could not download this URL."
                    self?.showMessage("Download failed", detail)
                }
            }
        }
        do {
            try process.run()
        } catch {
            showMessage("Download failed", error.localizedDescription)
        }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Output Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: outputFolderKey)
        showMessage("Output folder updated", "New native results will be saved in \(url.path).")
    }

    func installFFmpeg() {
        let alert = NSAlert()
        alert.messageText = "Install FFmpeg with Homebrew?"
        alert.informativeText = "Homebrew will download and install FFmpeg for native video and audio tools."
        alert.addButton(withTitle: "Install")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard findExecutable(named: "brew") != nil else {
            showMessage("Homebrew unavailable", "Install Homebrew first, then use this command again.")
            return
        }
        runHomebrew(arguments: ["install", "ffmpeg"])
    }

    func toggleDictation() {
        if dictating {
            stopDictation()
        } else {
            startDictation()
        }
    }

    func searchFiles() {
        let alert = NSAlert()
        alert.messageText = "Search Files"
        alert.informativeText = "Search file names and indexed text. macOS 14+ ranks results by meaning when its local language model is installed."
        let field = NSTextField(string: "")
        field.placeholderString = "Search for a file or phrase"
        field.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Search")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let term = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }

        metadataObserver.map(NotificationCenter.default.removeObserver)
        metadataQuery?.stop()
        let query = NSMetadataQuery()
        metadataQuery = query
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        query.predicate = NSPredicate(
            format: "(kMDItemFSName like[c] %@) OR (kMDItemTextContent like[c] %@)",
            "*\(term)*", "*\(term)*"
        )
        metadataObserver = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: query,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let query = self.metadataQuery else { return }
                self.finishFileSearch(query, term: term)
            }
        }
        query.start()
    }

    func summarizeClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            showMessage("Summarize Clipboard", "Copy some text first.")
            return
        }
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            Task { @MainActor [weak self] in
                do {
                    let response = try await LanguageModelSession().respond(to: "Summarize this text in three concise sentences:\n\n\(text)")
                    self?.copyToClipboard(response.content)
                    self?.showMessage("Summary copied", "Apple Intelligence created a local summary and copied it to the clipboard.")
                } catch {
                    self?.copySimpleSummary(text)
                }
            }
            return
        }
        copySimpleSummary(text)
    }

    private func copySimpleSummary(_ text: String) {
        let tagger = NLTagger(tagSchemes: [.tokenType])
        tagger.string = text
        var sentences: [String] = []
        let range = text.startIndex..<text.endIndex
        tagger.enumerateTags(in: range, unit: .sentence, scheme: .tokenType, options: []) { _, sentenceRange in
            sentences.append(String(text[sentenceRange]).trimmingCharacters(in: .whitespacesAndNewlines))
            return sentences.count < 3
        }
        let summary = sentences.isEmpty ? String(text.prefix(420)) : sentences.joined(separator: " ")
        copyToClipboard(summary)
        showMessage("Summary copied", "The first three sentences were copied to the clipboard.")
    }

    private func chooseFile(contentTypes: [UTType], title: String, completion: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = contentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        completion(url)
    }

    private func chooseFiles(contentTypes: [UTType], title: String, completion: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = contentTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        completion(panel.urls)
    }

    private func downloadsFolder() -> URL {
        // One-time migration from the ToolkitLove defaults key.
        if UserDefaults.standard.string(forKey: outputFolderKey) == nil,
           let legacyPath = UserDefaults.standard.string(forKey: "ToolkitLove.outputFolder") {
            UserDefaults.standard.set(legacyPath, forKey: outputFolderKey)
            UserDefaults.standard.removeObject(forKey: "ToolkitLove.outputFolder")
        }
        let folder: URL
        if let path = UserDefaults.standard.string(forKey: outputFolderKey), !path.isEmpty {
            folder = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
            folder = downloads.appendingPathComponent("ToolKit", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func findExecutable(named name: String) -> URL? {
        let pathCandidates = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent(name) }
        let candidates = pathCandidates + [
            Bundle.main.resourceURL?.appendingPathComponent("Runtime", isDirectory: true).appendingPathComponent(name),
            URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"),
            URL(fileURLWithPath: "/usr/local/bin/\(name)"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/\(name)"),
            URL(fileURLWithPath: "/usr/bin/\(name)")
        ].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func runHomebrew(arguments: [String]) {
        guard let brew = findExecutable(named: "brew") else { return }
        let pipe = Pipe()
        let process = Process()
        process.executableURL = brew
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { [weak self] process in
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let detail = output.split(whereSeparator: { $0.isNewline }).last.map(String.init) ?? "Homebrew did not return a status."
            DispatchQueue.main.async {
                if process.terminationStatus == 0 {
                    self?.showMessage("FFmpeg installed", "FFmpeg is ready for native media tools.")
                } else {
                    self?.showMessage("FFmpeg install failed", detail)
                }
            }
        }
        do {
            try process.run()
        } catch {
            showMessage("FFmpeg install failed", error.localizedDescription)
        }
    }

    private func runOCR(_ url: URL) {
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff), let cgImage = bitmap.cgImage else {
            showMessage("Text extraction failed", "The selected image could not be read.")
            return
        }
        let request = VNRecognizeTextRequest { [weak self] request, error in
            let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
            Task { @MainActor [weak self] in
                guard error == nil, !lines.isEmpty else {
                    self?.showMessage("Text extraction failed", "No readable text was found in the image.")
                    return
                }
                self?.copyToClipboard(lines.joined(separator: "\n"))
                self?.showMessage("Text copied", "Extracted text was copied to the clipboard.")
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        DispatchQueue.global(qos: .userInitiated).async { [request, weak self] in
            do { try VNImageRequestHandler(cgImage: cgImage).perform([request]) }
            catch { Task { @MainActor [weak self] in self?.showMessage("Text extraction failed", error.localizedDescription) } }
        }
    }

    private func runTranscription(_ url: URL) {
        SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
            guard authorization == .authorized else {
                Task { @MainActor [weak self] in self?.showMessage("Transcription unavailable", "Speech Recognition permission is required.") }
                return
            }
            Task { @MainActor [weak self] in
                guard let self, let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable else {
                    self?.showMessage("Transcription unavailable", "Speech Recognition is not available on this Mac.")
                    return
                }
                guard recognizer.supportsOnDeviceRecognition else {
                    self.showMessage("Transcription unavailable", "On-device speech recognition is not available for the current language.")
                    return
                }
                guard self.transcriptionTask == nil else {
                    self.showMessage("Transcription already running", "Wait for the current transcript before starting another.")
                    return
                }
                let request = SFSpeechURLRecognitionRequest(url: url)
                request.requiresOnDeviceRecognition = true
                self.transcriptionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    if let error {
                        let detail = error.localizedDescription
                        Task { @MainActor [weak self] in
                            self?.transcriptionTask = nil
                            self?.showMessage("Transcription failed", detail)
                        }
                    } else if let result, result.isFinal {
                        let transcript = result.bestTranscription.formattedString
                        Task { @MainActor [weak self] in
                            self?.transcriptionTask = nil
                            self?.copyToClipboard(transcript)
                            self?.showMessage("Transcript copied", "The transcript was copied to the clipboard.")
                        }
                    }
                }
            }
        }
    }

    private func runAudioCleanup(_ url: URL) {
        // shortcut: fixed EQ cleanup, replace with a neural denoiser when a supported macOS model API is available.
        do {
            let input = try AVAudioFile(forReading: url)
            guard let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: input.fileFormat.sampleRate,
                channels: input.fileFormat.channelCount,
                interleaved: false
            ) else { throw NSError(domain: "ToolKit", code: 1, userInfo: [NSLocalizedDescriptionKey: "The audio format is not supported."]) }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(input.length)) else {
                throw NSError(domain: "ToolKit", code: 2, userInfo: [NSLocalizedDescriptionKey: "The audio file is too large to process."])
            }
            try input.read(into: buffer)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let equalizer = AVAudioUnitEQ(numberOfBands: 2)
            let highPass = equalizer.bands[0]
            highPass.filterType = .highPass
            highPass.frequency = 80
            highPass.bandwidth = 0.5
            highPass.bypass = false
            let lowPass = equalizer.bands[1]
            lowPass.filterType = .lowPass
            lowPass.frequency = 16_000
            lowPass.bandwidth = 0.5
            lowPass.bypass = false
            engine.attach(player)
            engine.attach(equalizer)
            engine.connect(player, to: equalizer, format: format)
            engine.connect(equalizer, to: engine.mainMixerNode, format: format)
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            try engine.start()
            player.scheduleBuffer(buffer)
            player.play()

            let destination = audioCleanupDestination(for: url)
            let output = try AVAudioFile(forWriting: destination, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let renderedBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
                throw NSError(domain: "ToolKit", code: 3, userInfo: [NSLocalizedDescriptionKey: "The output buffer could not be created."])
            }
            var remaining = AVAudioFramePosition(buffer.frameLength)
            while remaining > 0 {
                let frames = AVAudioFrameCount(min(Int64(renderedBuffer.frameCapacity), remaining))
                let status = try engine.renderOffline(frames, to: renderedBuffer)
                guard status == .success else {
                    if status == .insufficientDataFromInputNode { break }
                    throw NSError(domain: "ToolKit", code: 4, userInfo: [NSLocalizedDescriptionKey: "Audio processing stopped before the output was complete."])
                }
                try output.write(from: renderedBuffer)
                remaining -= Int64(frames)
            }
            engine.stop()
            showMessage("Audio cleaned", "Saved a new WAV file in \(downloadsFolder().path).")
        } catch {
            showMessage("Audio cleanup failed", error.localizedDescription)
        }
    }

    private func audioCleanupDestination(for source: URL) -> URL {
        let folder = downloadsFolder()
        let stem = source.deletingPathExtension().lastPathComponent
        return folder.appendingPathComponent("\(stem)-cleaned-\(UUID().uuidString.prefix(8)).wav")
    }

    private func runVideoMerge(_ urls: [URL]) {
        let composition = AVMutableComposition()
        var cursor = CMTime.zero
        var insertedVideo = false
        do {
            for url in urls {
                let asset = AVAsset(url: url)
                guard let video = asset.tracks(withMediaType: .video).first else { continue }
                let range = CMTimeRange(start: .zero, duration: asset.duration)
                let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                try videoTrack?.insertTimeRange(range, of: video, at: cursor)
                insertedVideo = true
                if let audio = asset.tracks(withMediaType: .audio).first {
                    let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                    try audioTrack?.insertTimeRange(range, of: audio, at: cursor)
                }
                cursor = CMTimeAdd(cursor, asset.duration)
            }
            guard insertedVideo else {
                showMessage("Video merge failed", "No usable video tracks were selected.")
                return
            }
            exportVideo(composition, source: urls[0], suffix: "merged")
        } catch {
            showMessage("Video merge failed", error.localizedDescription)
        }
    }

    private func runAudioReplacement(video: URL, audio: URL) {
        let videoAsset = AVAsset(url: video)
        let audioAsset = AVAsset(url: audio)
        guard let videoTrack = videoAsset.tracks(withMediaType: .video).first,
              let audioTrack = audioAsset.tracks(withMediaType: .audio).first else {
            showMessage("Audio replacement failed", "The selected files do not contain usable tracks.")
            return
        }
        let composition = AVMutableComposition()
        do {
            let videoRange = CMTimeRange(start: .zero, duration: videoAsset.duration)
            try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(videoRange, of: videoTrack, at: .zero)
            let audioDuration = CMTimeMinimum(videoAsset.duration, audioAsset.duration)
            try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(CMTimeRange(start: .zero, duration: audioDuration), of: audioTrack, at: .zero)
            exportVideo(composition, source: video, suffix: "new-audio")
        } catch {
            showMessage("Audio replacement failed", error.localizedDescription)
        }
    }

    private func runSubtitleBurnIn(video: URL, subtitles: URL) {
        let asset = AVAsset(url: video)
        guard let sourceTrack = asset.tracks(withMediaType: .video).first,
              let text = try? String(contentsOf: subtitles, encoding: .utf8) else {
            showMessage("Subtitle burn-in failed", "The video or SRT file could not be read.")
            return
        }
        let composition = AVMutableComposition()
        do {
            let range = CMTimeRange(start: .zero, duration: asset.duration)
            try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: sourceTrack, at: .zero)
            if let audio = asset.tracks(withMediaType: .audio).first {
                try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(range, of: audio, at: .zero)
            }
            let size = sourceTrack.naturalSize.applying(sourceTrack.preferredTransform)
            let renderSize = CGSize(width: abs(size.width), height: abs(size.height))
            let videoLayer = CALayer()
            videoLayer.frame = CGRect(origin: .zero, size: renderSize)
            let parentLayer = CALayer()
            parentLayer.frame = videoLayer.frame
            parentLayer.addSublayer(videoLayer)
            for cue in parseSRT(text) {
                let layer = CATextLayer()
                layer.string = cue.text
                layer.font = NSFont.systemFont(ofSize: 30, weight: .semibold)
                layer.fontSize = 30
                layer.alignmentMode = .center
                layer.foregroundColor = NSColor.white.cgColor
                layer.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
                layer.contentsScale = 2
                layer.frame = CGRect(x: 40, y: 32, width: max(100, renderSize.width - 80), height: 70)
                layer.opacity = 0
                let animation = CAKeyframeAnimation(keyPath: "opacity")
                animation.values = [0, 1, 1, 0]
                animation.keyTimes = [0, 0.01, 0.99, 1]
                animation.beginTime = cue.start.seconds + AVCoreAnimationBeginTimeAtZero
                animation.duration = max(0.1, cue.end.seconds - cue.start.seconds)
                animation.isRemovedOnCompletion = false
                animation.fillMode = .both
                layer.add(animation, forKey: "subtitle")
                parentLayer.addSublayer(layer)
            }
            let videoComposition = AVMutableVideoComposition()
            videoComposition.renderSize = renderSize
            videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = range
            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: composition.tracks(withMediaType: .video)[0])
            instruction.layerInstructions = [layerInstruction]
            videoComposition.instructions = [instruction]
            videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parentLayer)
            exportVideo(composition, source: video, suffix: "subtitled", videoComposition: videoComposition)
        } catch {
            showMessage("Subtitle burn-in failed", error.localizedDescription)
        }
    }

    private struct SubtitleCue { let start: CMTime; let end: CMTime; let text: String }

    private func parseSRT(_ source: String) -> [SubtitleCue] {
        source.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .compactMap { block in
                let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                guard let timing = lines.first(where: { $0.contains(" --> ") }) else { return nil }
                let parts = timing.components(separatedBy: " --> ")
                guard parts.count == 2, let start = parseSRTTime(parts[0]), let end = parseSRTTime(parts[1]) else { return nil }
                let textStart = (lines.firstIndex(of: timing) ?? 0) + 1
                return SubtitleCue(start: start, end: end, text: lines.dropFirst(textStart).joined(separator: "\n"))
            }
    }

    private func parseSRTTime(_ value: String) -> CMTime? {
        let parts = value.replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard parts.count == 3, let hours = Double(parts[0]), let minutes = Double(parts[1]), let seconds = Double(parts[2]) else { return nil }
        return CMTime(seconds: hours * 3600 + minutes * 60 + seconds, preferredTimescale: 600)
    }

    private func exportVideo(_ asset: AVAsset, source: URL, suffix: String, videoComposition: AVVideoComposition? = nil) {
        let destination = mediaDestination(for: source, suffix: suffix)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            showMessage("Export failed", "This media format cannot be exported on this Mac.")
            return
        }
        exporter.outputURL = destination
        exporter.outputFileType = .mp4
        exporter.videoComposition = videoComposition
        exporter.exportAsynchronously { [weak self] in
            let completed = exporter.status == .completed
            let errorMessage = exporter.error?.localizedDescription ?? "The media export did not complete."
            Task { @MainActor [weak self] in
                guard let self else { return }
                if completed {
                    self.showMessage("Export complete", "Saved the new video in \(self.downloadsFolder().path).")
                } else {
                    self.showMessage("Export failed", errorMessage)
                }
            }
        }
    }

    private func mediaDestination(for source: URL, suffix: String) -> URL {
        let folder = downloadsFolder()
        let stem = source.deletingPathExtension().lastPathComponent
        return folder.appendingPathComponent("\(stem)-\(suffix)-\(UUID().uuidString.prefix(8)).mp4")
    }

    private func startDictation() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
            guard authorization == .authorized else {
                Task { @MainActor [weak self] in self?.showMessage("Dictation unavailable", "Speech Recognition permission is required.") }
                return
            }
            Task { @MainActor [weak self] in self?.beginDictationCapture() }
        }
    }

    private func beginDictationCapture() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable else {
            showMessage("Dictation unavailable", "Speech Recognition is not available on this Mac.")
            return
        }
        guard !dictating else { return }
        guard recognizer.supportsOnDeviceRecognition else {
            showMessage("Dictation unavailable", "On-device speech recognition is not available for the current language.")
            return
        }
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            showMessage("Dictation unavailable", "Connect or select an available microphone and try again.")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        speechTask = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let result else { return }
            Task { @MainActor [weak self] in self?.copyToClipboard(result.bestTranscription.formattedString) }
        }
        engine.prepare()
        do {
            try engine.start()
            audioEngine = engine
            speechRequest = request
            dictating = true
        } catch {
            input.removeTap(onBus: 0)
            request.endAudio()
            speechTask?.cancel()
            speechTask = nil
            showMessage("Dictation unavailable", error.localizedDescription)
        }
    }

    private func stopDictation() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        speechRequest?.endAudio()
        speechTask?.cancel()
        audioEngine = nil
        speechRequest = nil
        speechTask = nil
        dictating = false
    }

    private func finishFileSearch(_ query: NSMetadataQuery, term: String) {
        query.stop()
        if let metadataObserver { NotificationCenter.default.removeObserver(metadataObserver) }
        metadataObserver = nil
        let items = (0..<min(query.resultCount, 100)).compactMap { query.result(at: $0) as? NSMetadataItem }
        if #available(macOS 14.0, *), let body = semanticSearchBody(items, term: term) {
            showMessage("Smart search results", body)
            return
        }
        let urls = items.prefix(10).compactMap { $0.value(forAttribute: kMDItemPath as String) as? String }
        let body = urls.isEmpty ? "No indexed files matched \"\(term)\"." : urls.joined(separator: "\n")
        showMessage("Search results", body)
    }

    private func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func showMessage(_ title: String, _ body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: "Done")
        alert.runModal()
    }
}

@available(macOS 15.0, *)
extension NativeMacTools {
    var translationConfiguration: TranslationSession.Configuration? {
        guard translationRequested else { return nil }
        return TranslationSession.Configuration(target: Locale.Language(identifier: Locale.current.language.languageCode?.identifier ?? "en"))
    }

    func translateClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            showMessage("Translate Clipboard", "Copy some text first.")
            return
        }
        pendingTranslationText = text
        translationRequested = true
    }

    func translate(using session: TranslationSession) async {
        guard let text = pendingTranslationText else { return }
        defer {
            pendingTranslationText = nil
            translationRequested = false
        }
        do {
            let response = try await session.translate(text)
            copyToClipboard(response.targetText)
            showMessage("Translation copied", "The translated text was copied to the clipboard.")
        } catch {
            showMessage("Translation failed", error.localizedDescription)
        }
    }
}

@available(macOS 14.0, *)
extension NativeMacTools {
    func downloadAIModels() {
        let alert = NSAlert()
        alert.messageText = "Download Local AI Models?"
        alert.informativeText = "macOS will download the local language model used for semantic file search. The model stays on this Mac after setup."
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let model = NLContextualEmbedding(language: .english) else { return }
        if model.hasAvailableAssets {
            showMessage("Model ready", "The local semantic search model is already installed.")
            return
        }
        Task { @MainActor [weak self] in
            do {
                let result = try await model.requestAssets()
                switch result {
                case .available:
                    self?.showMessage("Model ready", "The local semantic search model is installed.")
                case .notAvailable, .error:
                    self?.showMessage("Model download failed", "macOS could not download the local language model.")
                @unknown default:
                    self?.showMessage("Model download failed", "macOS returned an unknown model status.")
                }
            } catch {
                self?.showMessage("Model download failed", error.localizedDescription)
            }
        }
    }

    func semanticSearchBody(_ items: [NSMetadataItem], term: String) -> String? {
        guard let model = NLContextualEmbedding(language: .english), model.hasAvailableAssets else { return nil }
        do {
            try model.load()
            defer { model.unload() }
            guard let queryVector = embeddingVector(for: term, model: model) else { return nil }
            let ranked = items.compactMap { item -> (path: String, score: Double)? in
                guard let path = item.value(forAttribute: kMDItemPath as String) as? String else { return nil }
                let text = (item.value(forAttribute: kMDItemTextContent as String) as? String) ?? URL(fileURLWithPath: path).lastPathComponent
                guard let vector = embeddingVector(for: text, model: model) else { return nil }
                return (path, cosineSimilarity(queryVector, vector))
            }
            guard !ranked.isEmpty else { return nil }
            return ranked.sorted { $0.score > $1.score }
                .prefix(10)
                .map { String(format: "%.2f  %@", $0.score, $0.path) }
                .joined(separator: "\n")
        } catch {
            return nil
        }
    }

    func embeddingVector(for text: String, model: NLContextualEmbedding) -> [Double]? {
        let result = try? model.embeddingResult(for: String(text.prefix(2_000)), language: .english)
        guard let result else { return nil }
        var vector = Array(repeating: 0.0, count: model.dimension)
        var count = 0
        result.enumerateTokenVectors(in: result.string.startIndex..<result.string.endIndex) { token, _ in
            guard token.count == vector.count else { return true }
            for index in token.indices { vector[index] += token[index] }
            count += 1
            return true
        }
        guard count > 0 else { return nil }
        return vector.map { $0 / Double(count) }
    }

    func cosineSimilarity(_ lhs: [Double], _ rhs: [Double]) -> Double {
        guard lhs.count == rhs.count else { return 0 }
        let dot = zip(lhs, rhs).reduce(0) { $0 + $1.0 * $1.1 }
        let left = sqrt(lhs.reduce(0) { $0 + $1 * $1 })
        let right = sqrt(rhs.reduce(0) { $0 + $1 * $1 })
        return left > 0 && right > 0 ? dot / (left * right) : 0
    }
}
