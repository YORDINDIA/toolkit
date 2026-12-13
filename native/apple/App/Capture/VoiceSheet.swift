#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit

/// Records an M4A memo with a live level meter. The existing voice engine
/// trims, normalises, and re-containers the file.
final class VoiceCaptureModel: NSObject, ObservableObject, AVAudioRecorderDelegate, @unchecked Sendable {
    @Published private(set) var denied = false
    @Published private(set) var recording = false
    @Published private(set) var paused = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var level: Double = 0
    @Published private(set) var errorText: String?

    private var recorder: AVAudioRecorder?
    private var ticker: Timer?
    private var url: URL?

    func begin() {
        Task {
            let state = await CapturePermission.microphone()
            if state == .denied {
                await MainActor.run { self.denied = true }
            }
        }
    }

    func start() {
        guard recorder == nil else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            errorText = "The microphone is not available right now."
            return
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            recorder.delegate = self
            recorder.record()
            self.recorder = recorder
            self.url = url
            recording = true
            paused = false
            elapsed = 0
            level = 0
            startTicker()
        } catch {
            errorText = "Recording could not start: \(error.localizedDescription)"
        }
    }

    func togglePause() {
        guard let recorder else { return }
        if recorder.isRecording {
            recorder.pause()
            paused = true
        } else {
            recorder.record()
            paused = false
        }
    }

    /// Stops the recorder and returns the M4A bytes.
    func finish() -> CaptureResult? {
        guard let recorder, let url else { return nil }
        recorder.stop()
        stopTicker()
        defer {
            self.recorder = nil
            self.url = nil
            recording = false
            paused = false
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            errorText = "The recording was empty. Try again."
            return nil
        }
        try? FileManager.default.removeItem(at: url)
        return CaptureResult(files: [NamedBytes(name: "voice-memo.m4a", data: data, typeIdentifier: "audio/mp4")])
    }

    func cancel() {
        recorder?.stop()
        stopTicker()
        if let url { try? FileManager.default.removeItem(at: url) }
        recorder = nil
        self.url = nil
        recording = false
        paused = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self, let recorder = self.recorder else { return }
            recorder.updateMeters()
            let db = Double(recorder.averagePower(forChannel: 0))
            let normalized = max(0, min(1, (db + 55) / 55))
            self.level = self.level * 0.55 + normalized * 0.45
            self.elapsed = recorder.currentTime
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}

struct VoiceSheet: View {
    let onComplete: (CaptureResult) -> Void
    let onClose: () -> Void

    @StateObject private var model = VoiceCaptureModel()

    var body: some View {
        CaptureChrome(title: CaptureKind.voice.title, onClose: {
            model.cancel()
            onClose()
        }) {
            Group {
                if model.denied {
                    CapturePermissionView(
                        title: "Microphone access is off",
                        message: "Allow microphone access in Settings to record a memo. You can keep importing audio files without it.",
                        onOpenSettings: { CapturePermission.openSettings() }
                    )
                } else {
                    recorderBody
                }
            }
        }
        .onAppear { model.begin() }
        .onDisappear { model.cancel() }
    }

    private var recorderBody: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)

            Text(TKFormat.duration(model.elapsed))
                .font(.system(size: 54, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(TKTheme.foreground)
                .accessibilityLabel("Recording length \(TKFormat.duration(model.elapsed))")

            levelMeter

            Text(model.recording ? (model.paused ? "Paused" : "Recording") : "Tap to record a voice memo")
                .font(.subheadline)
                .foregroundStyle(TKTheme.mutedForeground)

            if let error = model.errorText {
                ErrorBanner(message: error)
                    .padding(.horizontal, 20)
            }

            Spacer(minLength: 0)

            if model.recording {
                HStack(spacing: 12) {
                    Button {
                        model.togglePause()
                    } label: {
                        Label(model.paused ? "Resume" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(TKTheme.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(TKTheme.foreground)
                    }
                    .buttonStyle(.plain)

                    Button {
                        if let result = model.finish() {
                            onComplete(result)
                            onClose()
                        }
                    } label: {
                        Label("Use Recording", systemImage: "checkmark")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(TKTheme.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.black.opacity(0.92))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
            } else {
                Button {
                    model.start()
                } label: {
                    ZStack {
                        Circle().fill(TKTheme.lime.opacity(0.18)).frame(width: 96, height: 96)
                        Circle().fill(TKTheme.lime).frame(width: 72, height: 72)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.black.opacity(0.9))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start recording")
            }

            Text("Audio stays on this device. Nothing is uploaded.")
                .font(.caption)
                .foregroundStyle(TKTheme.mutedForeground)
                .multilineTextAlignment(.center)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var levelMeter: some View {
        HStack(spacing: 5) {
            ForEach(0..<24, id: \.self) { index in
                let threshold = Double(index) / 24.0
                let active = model.recording && model.level > threshold
                Capsule()
                    .fill(active ? TKTheme.lime : TKTheme.secondary)
                    .frame(width: 5, height: CGFloat(12 + index))
            }
        }
        .frame(height: 44)
        .animation(.easeOut(duration: 0.08), value: model.level)
        .accessibilityHidden(true)
    }
}
#endif
