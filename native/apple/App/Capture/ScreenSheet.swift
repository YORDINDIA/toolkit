#if os(iOS)
import SwiftUI
import AVFoundation
import ReplayKit
import UIKit

/// Captures this app's screen with ReplayKit and writes an H.264/AAC MP4.
/// Recording stops when the app leaves the foreground, so only ToolKit
/// surfaces land in the file.
final class ScreenCaptureModel: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var available = RPScreenRecorder.shared().isAvailable
    @Published private(set) var recording = false
    @Published private(set) var finishing = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var errorText: String?

    private let recorder = RPScreenRecorder.shared()
    private let queue = DispatchQueue(label: "toolkit.screen.capture")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var outputURL: URL?
    private var sessionStarted = false
    private var startedAt: Date?
    private var ticker: Timer?
    private var onFinish: ((CaptureResult) -> Void)?

    func start(onFinish: @escaping (CaptureResult) -> Void) {
        self.onFinish = onFinish
        guard recorder.isAvailable else {
            errorText = "Screen recording is not available on this device. Use a real iPhone, or import a video file."
            return
        }
        outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-screen-\(UUID().uuidString).mp4")
        recorder.isMicrophoneEnabled = true
        recorder.startCapture { [weak self] sample, type, error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async { self.errorText = error.localizedDescription }
                return
            }
            self.queue.async { self.handle(sample, type: type) }
        } completionHandler: { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.errorText = "Screen recording could not start: \(error.localizedDescription)"
                    return
                }
                self.recording = true
                self.startedAt = Date()
                self.startTicker()
            }
        }
    }

    func stop() {
        guard recorder.isRecording, !finishing else { return }
        finishing = true
        recorder.stopCapture { [weak self] error in
            guard let self else { return }
            self.queue.async { self.finishWriting(error: error) }
        }
    }

    // MARK: Writer

    private func handle(_ sample: CMSampleBuffer, type: RPSampleBufferType) {
        switch type {
        case .video:
            if writer == nil { createWriter(with: sample) }
            guard let videoInput, writer?.status == .writing else { return }
            if videoInput.isReadyForMoreMediaData { videoInput.append(sample) }
        case .audioApp, .audioMic:
            guard let audioInput, writer?.status == .writing else { return }
            if audioInput.isReadyForMoreMediaData { audioInput.append(sample) }
        @unknown default:
            break
        }
    }

    private func createWriter(with sample: CMSampleBuffer) {
        guard let url = outputURL, let pixel = CMSampleBufferGetImageBuffer(sample) else { return }
        let width = CVPixelBufferGetWidth(pixel)
        let height = CVPixelBufferGetHeight(pixel)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            DispatchQueue.main.async { self.errorText = "The screen recording could not start writing." }
            return
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(1_500_000, min(width * height * 5, 20_000_000)),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        video.expectsMediaDataInRealTime = true
        guard writer.canAdd(video) else { return }
        writer.add(video)

        let audioSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000,
        ]
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        audio.expectsMediaDataInRealTime = true
        if writer.canAdd(audio) { writer.add(audio) }

        writer.startWriting()
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sample))
        self.writer = writer
        self.videoInput = video
        self.audioInput = audio
        self.sessionStarted = true
    }

    private func finishWriting(error: Error?) {
        guard let writer, sessionStarted else {
            DispatchQueue.main.async {
                self.cleanUp()
                self.errorText = error?.localizedDescription ?? "The recording was too short to save."
            }
            return
        }
        let url = outputURL
        videoInput?.markAsFinished()
        audioInput?.markAsFinished()
        writer.finishWriting {
            let completed = writer.status == .completed
            let data = completed ? url.flatMap { try? Data(contentsOf: $0) } : nil
            let failure = error?.localizedDescription
                ?? writer.error?.localizedDescription
                ?? "The recording could not be saved."
            if let url { try? FileManager.default.removeItem(at: url) }
            DispatchQueue.main.async {
                self.cleanUp()
                if let data, !data.isEmpty {
                    self.onFinish?(
                        CaptureResult(files: [NamedBytes(name: "screen-recording.mp4", data: data, typeIdentifier: "video/mp4")])
                    )
                } else {
                    self.errorText = failure
                }
            }
        }
    }

    private func cleanUp() {
        stopTicker()
        writer = nil
        videoInput = nil
        audioInput = nil
        sessionStarted = false
        outputURL = nil
        recording = false
        finishing = false
        startedAt = nil
    }

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, let startedAt = self.startedAt else { return }
            self.elapsed = Date().timeIntervalSince(startedAt)
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}

struct ScreenSheet: View {
    let onComplete: (CaptureResult) -> Void
    let onClose: () -> Void

    @StateObject private var model = ScreenCaptureModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        CaptureChrome(title: CaptureKind.screen.title, onClose: {
            if model.recording { model.stop() }
            onClose()
        }) {
            VStack(spacing: 20) {
                if !model.available {
                    EmptyStateView(
                        art: "empty",
                        title: "Screen recording needs an iPhone",
                        message: "ReplayKit is not available in this environment. You can import a video file on this device, or record on a real iPhone.",
                        actionTitle: "Close",
                        action: onClose
                    )
                    Spacer()
                } else {
                    Spacer(minLength: 8)
                    Image(systemName: "rectangle.dashed.badge.record")
                        .font(.system(size: 46, weight: .regular))
                        .foregroundStyle(TKTheme.accentInk)

                    Text("Records this app's screen")
                        .font(.headline)
                        .foregroundStyle(TKTheme.foreground)
                    Text("Recording stops when you leave ToolKit or lock the phone. Microphone audio is included. Nothing is uploaded.")
                        .font(.subheadline)
                        .foregroundStyle(TKTheme.mutedForeground)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 28)

                    if model.recording || model.finishing {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(.red)
                                .frame(width: 10, height: 10)
                            Text(model.finishing ? "Saving…" : "Recording \(TKFormat.duration(model.elapsed))")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(TKTheme.foreground)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(TKTheme.secondary, in: Capsule())
                    }

                    if let error = model.errorText {
                        ErrorBanner(message: error)
                            .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 0)

                    if model.recording {
                        Button {
                            model.stop()
                        } label: {
                            Label("Stop Recording", systemImage: "stop.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(TKTheme.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(TKTheme.foreground)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.finishing)
                        .padding(.horizontal, 20)
                    } else {
                        Button {
                            model.start { result in
                                onComplete(result)
                                onClose()
                            }
                        } label: {
                            Label("Start Recording", systemImage: "record.circle")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(TKTheme.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.black.opacity(0.92))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                    }
                    Spacer(minLength: 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active, model.recording {
                model.stop()
            }
        }
    }
}
#endif
