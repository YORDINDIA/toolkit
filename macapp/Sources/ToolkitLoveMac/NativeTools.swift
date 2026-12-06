import AVFoundation
import AppKit
import Combine
import NaturalLanguage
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
    private var speechTask: SFSpeechRecognitionTask?
    private var metadataQuery: NSMetadataQuery?
    private var metadataObserver: NSObjectProtocol?
    private var pendingTranslationText: String?

    func toggleKeepAwake() {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
            keepAwake = false
            return
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "Toolkit Love Keep Awake"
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
        alert.informativeText = "Search file names and indexed text on this Mac."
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
                let request = SFSpeechURLRecognitionRequest(url: url)
                request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
                self.speechTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    guard let result, result.isFinal || error != nil else { return }
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if let error { self.showMessage("Transcription failed", error.localizedDescription) }
                        else { self.copyToClipboard(result.bestTranscription.formattedString); self.showMessage("Transcript copied", "The transcript was copied to the clipboard.") }
                    }
                }
            }
        }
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
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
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
        let urls = (0..<min(query.resultCount, 10)).compactMap { query.result(at: $0) as? NSMetadataItem }
            .compactMap { $0.value(forAttribute: kMDItemPath as String) as? String }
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
