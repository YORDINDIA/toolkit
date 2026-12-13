#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit

/// Camera preview plus still capture. In QR mode it also watches metadata and
/// photographs the frame that carried the code, so the existing image scanner
/// does the decoding.
final class CameraCaptureModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    @Published private(set) var ready = false
    @Published private(set) var denied = false
    @Published private(set) var torchOn = false
    @Published private(set) var errorText: String?
    @Published private(set) var lastScan: String?

    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let metadataOutput = AVCaptureMetadataOutput()
    private let sessionQueue = DispatchQueue(label: "toolkit.camera.session")
    private var videoInput: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .back
    private var wantsScanning = false
    private var pendingPayload: String?
    private var isCapturing = false
    private var onPhoto: ((CaptureResult) -> Void)?

    func begin(scanning: Bool, onPhoto: @escaping (CaptureResult) -> Void) {
        wantsScanning = scanning
        self.onPhoto = onPhoto
        Task {
            let state = await CapturePermission.camera()
            if state == .denied {
                await MainActor.run { self.denied = true }
                return
            }
            sessionQueue.async { self.configureSession() }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func capture() {
        sessionQueue.async { self.captureStill(payload: nil) }
    }

    func flip() {
        position = position == .back ? .front : .back
        sessionQueue.async { self.replaceInput() }
    }

    func toggleTorch() {
        guard let device = videoInput?.device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = device.torchMode == .on ? .off : .on
            let on = device.torchMode == .on
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.torchOn = on }
        } catch {
            DispatchQueue.main.async { self.errorText = error.localizedDescription }
        }
    }

    // MARK: Session

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
            ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async { self.errorText = "No camera is available on this device. Import a photo instead." }
            return
        }
        session.addInput(input)
        videoInput = input

        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            if let largest = device.activeFormat.supportedMaxPhotoDimensions.max(by: { lhs, rhs in
                lhs.width * lhs.height < rhs.width * rhs.height
            }) {
                photoOutput.maxPhotoDimensions = largest
            }
        }

        if wantsScanning, session.canAddOutput(metadataOutput) {
            session.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
            let desired: [AVMetadataObject.ObjectType] = [.qr]
            metadataOutput.metadataObjectTypes = desired.filter { metadataOutput.availableMetadataObjectTypes.contains($0) }
        }

        session.commitConfiguration()
        if !session.isRunning { session.startRunning() }
        DispatchQueue.main.async { self.ready = true }
    }

    private func replaceInput() {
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

    private func captureStill(payload: String?) {
        guard ready, !isCapturing else { return }
        isCapturing = true
        pendingPayload = payload
        let settings: AVCapturePhotoSettings
        if photoOutput.availablePhotoCodecTypes.contains(.jpeg) {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        } else {
            settings = AVCapturePhotoSettings()
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    // MARK: Delegates

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        let payload = pendingPayload
        pendingPayload = nil
        isCapturing = false
        DispatchQueue.main.async {
            if let data {
                let name = payload == nil ? "camera-photo.jpg" : "qr-scan.jpg"
                self.onPhoto?(
                    CaptureResult(
                        files: [NamedBytes(name: name, data: data, typeIdentifier: "image/jpeg")],
                        text: payload
                    )
                )
            } else if let payload {
                self.onPhoto?(CaptureResult(files: [], text: payload))
            } else {
                self.errorText = error?.localizedDescription ?? "The camera could not save the photo."
            }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard pendingPayload == nil, !isCapturing else { return }
        guard let code = metadataObjects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first, !code.isEmpty else {
            return
        }
        lastScan = code
        sessionQueue.async { self.captureStill(payload: code) }
    }
}

struct CameraPreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        if uiView.previewLayer.session !== session { uiView.previewLayer.session = session }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

struct CameraSheet: View {
    let kind: CaptureKind
    let onComplete: (CaptureResult) -> Void
    let onClose: () -> Void

    @StateObject private var model = CameraCaptureModel()

    var body: some View {
        CaptureChrome(title: kind.title, onClose: onClose) {
            Group {
                if model.denied {
                    CapturePermissionView(
                        title: "Camera access is off",
                        message: "Allow camera access in Settings to take photos and scan codes. You can keep importing image files without it.",
                        onOpenSettings: { CapturePermission.openSettings() }
                    )
                } else {
                    cameraBody
                }
            }
        }
        .onAppear {
            model.begin(scanning: kind == .qr) { result in
                onComplete(result)
                onClose()
            }
        }
        .onDisappear { model.stop() }
    }

    private var cameraBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreviewLayerView(session: model.session)
                .ignoresSafeArea()

            VStack {
                if kind == .qr {
                    VStack(spacing: 6) {
                        Text(model.lastScan ?? "Point the camera at a QR code")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Text("ToolKit reads the code on this device. Nothing is uploaded.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(16)
                }

                Spacer()

                if let error = model.errorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(.red.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 16)
                }

                controls
                    .padding(.bottom, 20)
            }
        }
    }

    private var controls: some View {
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

            Button {
                model.capture()
            } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72)
                    Circle().fill(.white).frame(width: 58, height: 58)
                }
            }
            .accessibilityLabel(kind == .qr ? "Capture code" : "Take photo")

            Button {
                model.toggleTorch()
            } label: {
                Image(systemName: model.torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .accessibilityLabel(model.torchOn ? "Turn torch off" : "Turn torch on")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.black.opacity(0.35), in: Capsule())
        .disabled(!model.ready)
    }
}
#endif
