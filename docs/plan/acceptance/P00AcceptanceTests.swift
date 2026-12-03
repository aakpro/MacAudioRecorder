import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
@MainActor
final class P00AcceptanceTests: XCTestCase {
    private final class FakeApp: TerminableApp {
        let processIdentifier: pid_t = -1
        private(set) var terminateCalls = 0
        func terminate() -> Bool {
            terminateCalls += 1
            return true
        }
    }

    func testEnforceAsksOnlyTheGivenAppsToQuit() {
        let first = FakeApp()
        let second = FakeApp()
        XCTAssertEqual(SingleInstanceManager.shared.enforceSingleInstance(others: [first, second]), 2)
        XCTAssertEqual(first.terminateCalls, 1)
        XCTAssertEqual(second.terminateCalls, 1)
    }

    func testEnforceWithoutOtherAppsDoesNothing() {
        XCTAssertEqual(SingleInstanceManager.shared.enforceSingleInstance(others: []), 0)
    }
}
