import Foundation
import CoreGraphics
import AppKit
import ScreenCaptureKit
import AVFoundation

@MainActor
public final class PermissionManager: ObservableObject {
    @Published public private(set) var hasScreenCapturePermission: Bool = false
    @Published public private(set) var hasMicrophonePermission: Bool = false
    @Published public private(set) var microphoneStatus: AVAuthorizationStatus = .notDetermined

    public init() {
        checkPermission()
    }

    @discardableResult
    public func checkPermission() -> Bool {
        let authorizedScreen = CGPreflightScreenCaptureAccess()
        self.hasScreenCapturePermission = authorizedScreen

        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        self.microphoneStatus = mic
        self.hasMicrophonePermission = (mic == .authorized)

        return authorizedScreen
    }

    public func requestPermission() {
        if !hasScreenCapturePermission {
            _ = CGRequestScreenCaptureAccess()
        }

        if !hasMicrophonePermission && microphoneStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.checkPermission()
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.checkPermission()
        }
    }

    public func openSystemSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    public func openMicrophoneSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
