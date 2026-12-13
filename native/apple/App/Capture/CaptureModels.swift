import Foundation
import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

/// A live capture surface requested by a tool. Each kind returns files the
/// existing engines already know how to process.
enum CaptureKind: String, Identifiable, CaseIterable {
    case photo
    case qr
    case voice
    case video
    case screen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .photo: return "Camera"
        case .qr: return "Scan QR Code"
        case .voice: return "Voice Memo"
        case .video: return "Record Video"
        case .screen: return "Record Screen"
        }
    }
}

struct CaptureResult {
    var files: [NamedBytes] = []
    var text: String?
}

#if os(iOS)
enum CapturePermission {
    enum State { case granted, denied }

    static func camera() async -> State {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .granted
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        default:
            return .denied
        }
    }

    static func microphone() async -> State {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            return .granted
        case .undetermined:
            let granted = await withCheckedContinuation { continuation in
                session.requestRecordPermission { continuation.resume(returning: $0) }
            }
            return granted ? .granted : .denied
        default:
            return .denied
        }
    }

    @MainActor
    static func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
#endif

/// Shared sheet chrome: title, close button, and the capture body.
struct CaptureChrome<Content: View>: View {
    let title: String
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .background(TKTheme.background)
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", action: onClose)
                    }
                }
        }
    }
}

struct CapturePermissionView: View {
    let title: String
    let message: String
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(TKTheme.accentInk)
            Text(title)
                .font(.headline)
                .foregroundStyle(TKTheme.foreground)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(TKTheme.mutedForeground)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings", action: onOpenSettings)
                .buttonStyle(.borderedProminent)
                .tint(TKTheme.accentInk)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
