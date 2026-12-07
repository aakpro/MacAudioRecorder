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
    @Published public private(set) var needsResetOrRelaunch: Bool = false
    @Published public private(set) var lastResetFailed: Bool = false

    private var didAttemptSettingsGrant: Bool = false
    private var activationObserver: (any NSObjectProtocol)?

    private let preflightScreenCapture: @MainActor () -> Bool
    private let requestScreenCapture: @MainActor () -> Bool
    private let microphoneAuthStatus: @MainActor () -> AVAuthorizationStatus
    private let resetScreenCaptureTCC: @MainActor (String) -> Bool
    private let openURL: @MainActor (URL) -> Void
    private let relaunchHandler: @MainActor () -> Void

    public convenience init() {
        self.init(observeActivation: true)
    }

    public init(
        observeActivation: Bool = false,
        preflightScreenCapture: @escaping @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() },
        requestScreenCapture: @escaping @MainActor () -> Bool = { CGRequestScreenCaptureAccess() },
        microphoneAuthStatus: @escaping @MainActor () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .audio) },
        resetScreenCaptureTCC: @escaping @MainActor (String) -> Bool = PermissionManager.defaultResetScreenCaptureTCC,
        openURL: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) },
        relaunchHandler: @escaping @MainActor () -> Void = PermissionManager.defaultRelaunchApp
    ) {
        self.preflightScreenCapture = preflightScreenCapture
        self.requestScreenCapture = requestScreenCapture
        self.microphoneAuthStatus = microphoneAuthStatus
        self.resetScreenCaptureTCC = resetScreenCaptureTCC
        self.openURL = openURL
        self.relaunchHandler = relaunchHandler

        checkPermission()

        if observeActivation {
            activationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.checkPermission()
                }
            }
        }
    }

    isolated deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    @discardableResult
    public func checkPermission(fromUserAction: Bool = false) -> Bool {
        let authorizedScreen = preflightScreenCapture()
        self.hasScreenCapturePermission = authorizedScreen

        if authorizedScreen {
            self.needsResetOrRelaunch = false
            self.lastResetFailed = false
            self.didAttemptSettingsGrant = false
        } else if fromUserAction || didAttemptSettingsGrant {
            self.needsResetOrRelaunch = true
        }

        let mic = microphoneAuthStatus()
        self.microphoneStatus = mic
        self.hasMicrophonePermission = (mic == .authorized)

        return authorizedScreen
    }

    public func requestPermission() {
        if !hasScreenCapturePermission {
            _ = requestScreenCapture()
            didAttemptSettingsGrant = true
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
        if !hasScreenCapturePermission {
            _ = requestScreenCapture()
        }
        didAttemptSettingsGrant = true
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: urlString) {
            openURL(url)
        }
    }

    public func openMicrophoneSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        if let url = URL(string: urlString) {
            openURL(url)
        }
    }

    public func relaunch() {
        relaunchHandler()
    }

    public func resetAndRelaunch() {
        let bundleID = Bundle.main.bundleIdentifier ?? SingleInstanceManager.bundleIdentifier
        if resetScreenCaptureTCC(bundleID) {
            lastResetFailed = false
            relaunchHandler()
        } else {
            lastResetFailed = true
            needsResetOrRelaunch = true
        }
    }

    nonisolated public static func defaultResetScreenCaptureTCC(bundleIdentifier: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", bundleIdentifier]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    public static func defaultRelaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
