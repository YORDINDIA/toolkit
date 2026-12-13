import SwiftUI

/// Routes a capture request to the matching live surface. Live capture runs on
/// iPhone; the Mac build keeps file import.
struct CaptureSheet: View {
    let kind: CaptureKind
    let onComplete: (CaptureResult) -> Void
    let onClose: () -> Void

    var body: some View {
        #if os(iOS)
        switch kind {
        case .photo, .qr:
            CameraSheet(kind: kind, onComplete: onComplete, onClose: onClose)
        case .voice:
            VoiceSheet(onComplete: onComplete, onClose: onClose)
        case .video:
            VideoSheet(onComplete: onComplete, onClose: onClose)
        case .screen:
            ScreenSheet(onComplete: onComplete, onClose: onClose)
        }
        #else
        CaptureChrome(title: kind.title, onClose: onClose) {
            EmptyStateView(
                art: "empty",
                title: "Live capture runs on iPhone",
                message: "This Mac build processes imported files. Use the iPhone app to record from the camera, microphone, or screen.",
                actionTitle: "Close",
                action: onClose
            )
        }
        #endif
    }
}
