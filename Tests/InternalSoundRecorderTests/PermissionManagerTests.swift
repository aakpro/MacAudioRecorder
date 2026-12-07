import XCTest
import AppKit
@testable import InternalSoundRecorderCore

@MainActor
final class PermissionManagerTests: XCTestCase {

    func testInitialPermissionStateReflectsPreflight() {
        let manager = PermissionManager(
            preflightScreenCapture: { false },
            microphoneAuthStatus: { .authorized }
        )

        XCTAssertFalse(manager.hasScreenCapturePermission)
        XCTAssertTrue(manager.hasMicrophonePermission)
        XCTAssertFalse(manager.needsResetOrRelaunch)
    }

    func testUserCheckWhileDeniedFlagsNeedsResetOrRelaunch() {
        var screenGranted = false
        let manager = PermissionManager(
            preflightScreenCapture: { screenGranted },
            microphoneAuthStatus: { .denied }
        )

        XCTAssertFalse(manager.needsResetOrRelaunch)
        XCTAssertFalse(manager.checkPermission(fromUserAction: true))
        XCTAssertTrue(manager.needsResetOrRelaunch)

        screenGranted = true
        XCTAssertTrue(manager.checkPermission(fromUserAction: true))
        XCTAssertFalse(manager.needsResetOrRelaunch)
    }

    func testOpenSystemSettingsRequestsAccessAndFlagsOnReturn() {
        var didRequest = false
        var openedURL: URL?
        var screenGranted = false

        let manager = PermissionManager(
            observeActivation: true,
            preflightScreenCapture: { screenGranted },
            requestScreenCapture: {
                didRequest = true
                return false
            },
            microphoneAuthStatus: { .notDetermined },
            openURL: { url in openedURL = url }
        )

        manager.openSystemSettings()
        XCTAssertTrue(didRequest)
        XCTAssertEqual(
            openedURL?.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        )

        // Simulating returning from System Settings while TCC still rejects old signature
        XCTAssertFalse(manager.checkPermission())
        XCTAssertTrue(manager.needsResetOrRelaunch)

        // Simulating permission granted
        screenGranted = true
        XCTAssertTrue(manager.checkPermission())
        XCTAssertFalse(manager.needsResetOrRelaunch)
    }

    func testResetAndRelaunchSuccessAndFailure() {
        var relaunched = false
        var shouldResetSucceed = false

        let manager = PermissionManager(
            preflightScreenCapture: { false },
            microphoneAuthStatus: { .notDetermined },
            resetScreenCaptureTCC: { _ in shouldResetSucceed },
            relaunchHandler: { relaunched = true }
        )

        manager.resetAndRelaunch()
        XCTAssertTrue(manager.lastResetFailed)
        XCTAssertTrue(manager.needsResetOrRelaunch)
        XCTAssertFalse(relaunched)

        shouldResetSucceed = true
        manager.resetAndRelaunch()
        XCTAssertFalse(manager.lastResetFailed)
        XCTAssertTrue(relaunched)
    }
}
