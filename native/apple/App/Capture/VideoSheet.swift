#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit

/// Records an MP4 with the rear camera and the microphone.
final class VideoCaptureModel: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    @Published private(set) var ready = false
    @Published private(set) var denied = false
    @Published private(set) var recording = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var errorText: String?

    let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "toolkit.video.session")
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .back
    private var ticker: Timer?
    private var startedAt: Date?
    private var onFinish: ((CaptureResult) -> Void)?

    func begin(onFinish: @escaping (CaptureResult) -> Void) {
        self.onFinish = onFinish
        Task {
            let camera = await CapturePermission.camera()
            guard camera == .granted else {
                await MainActor.run { self.denied = true }
                return
            }
            let microphone = await CapturePermission.microphone()
            sessionQueue.async { self.configureSession(withAudio: microphone == .granted) }
        }
    }

    func startRecording() {
        guard ready, !movieOutput.isRecording else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolkit-video-\(UUID().uuidString).mp4")
        sessionQueue.async {
            self.movieOutput.maxRecordedDuration = CMTime(seconds: 1800, preferredTimescale: 600)
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
        startedAt = Date()
        elapsed = 0
        recording = true
        startTicker()
    }

    func stopRecording() {
        guard movieOutput.isRecording else { return }
        movieOutput.stopRecording()
    }

    func flip() {
        position = position == .back ? .front : .back
        sessionQueue.async { self.replaceVideoInput() }
    }

    func stopSession() {
        stopTicker()
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configureSession(withAudio: Bool) {
        session.beginConfiguration()
        session.sessionPreset = .high

        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
        } else {
            session.commitConfiguration()
            DispatchQueue.main.async { self.errorText = "No camera is available on this device. Import a video instead." }
            return
        }

        if withAudio, let microphone = AVCaptureDevice.default(for: .audio),
           let input = try? AVCaptureDeviceInput(device: microphone),
           session.canAddInput(input) {
            session.addInput(input)
            audioInput = input
        }

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            movieOutput.movieFragmentInterval = .invalid
        }

        session.commitConfiguration()
        if !session.isRunning { session.startRunning() }
        DispatchQueue.main.async { self.ready = true }
    }

    private func replaceVideoInput() {
        guard let current = videoInput else { return }
        session.beginConfiguration()
        session.removeInput(current)
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
        } else {
            session.addInput(current)
        }
        session.commitConfiguration()
    }

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let startedAt = self.startedAt {
                self.elapsed = Date().timeIntervalSince(startedAt)
            }
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        stopTicker()
        let data = try? Data(contentsOf: outputFileURL)
        try? FileManager.default.removeItem(at: outputFileURL)
        DispatchQueue.main.async {
            self.recording = false
            self.startedAt = nil
            if let data, !data.isEmpty {
                self.onFinish?(
                    CaptureResult(files: [NamedBytes(name: "webcam-recording.mp4", data: data, typeIdentifier: "video/mp4")])
                )
            } else {
                self.errorText = error?.localizedDescription ?? "The recording could not be saved."
            }
        }
    }
}

struct VideoSheet: View {
    let onComplete: (CaptureResult) -> Void
    let onClose: () -> Void

    @StateObject private var model = VideoCaptureModel()

    var body: some View {
        CaptureChrome(title: CaptureKind.video.title, onClose: {
            model.stopRecording()
            model.stopSession()
            onClose()
        }) {
            Group {
                if model.denied {
                    CapturePermissionView(
                        title: "Camera access is off",
                        message: "Allow camera access in Settings to record video. You can keep importing video files without it.",
                        onOpenSettings: { CapturePermission.openSettings() }
                    )
                } else {
                    recorderBody
                }
            }
        }
        .onAppear {
            model.begin { result in
                onComplete(result)
                onClose()
            }
        }
        .onDisappear { model.stopSession() }
    }

    private var recorderBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreviewLayerView(session: model.session)
                .ignoresSafeArea()

            VStack {
                HStack(spacing: 8) {
                    if model.recording {
                        Circle().fill(.red).frame(width: 10, height: 10)
                    }
                    Text(model.recording ? "Recording \(TKFormat.duration(model.elapsed))" : "Ready")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(.top, 12)

                Spacer()

                if let error = model.errorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(.red.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 16)
                }

                HStack(spacing: 28) {
                    Button {
                        model.flip()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .accessibilityLabel("Switch camera")
                    .disabled(model.recording)

                    Button {
                        if model.recording {
                            model.stopRecording()
                        } else {
                            model.startRecording()
                        }
                    } label: {
                        ZStack {
                            Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72)
                            if model.recording {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(.red)
                                    .frame(width: 30, height: 30)
                            } else {
                                Circle().fill(.red).frame(width: 58, height: 58)
                            }
                        }
                    }
                    .accessibilityLabel(model.recording ? "Stop recording" : "Start recording")

                    Color.clear.frame(width: 46, height: 46)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(.black.opacity(0.35), in: Capsule())
                .padding(.bottom, 20)
                .disabled(!model.ready)
            }
        }
    }
}
#endif
