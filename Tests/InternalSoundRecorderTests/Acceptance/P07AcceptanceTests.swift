import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
@MainActor
final class P07AcceptanceTests: XCTestCase {

    private struct Failure: LocalizedError { var errorDescription: String? { "no network" } }

    private final class FakeInstaller: WhisperModelInstalling, @unchecked Sendable {
        var installed: Set<WhisperModel> = []
        var downloadFails = false
        var prepareFails = false
        private(set) var downloads: [WhisperModel] = []

        func installedFolder(for model: WhisperModel) -> URL? {
            installed.contains(model) ? URL(fileURLWithPath: "/fake/\(model.rawValue)") : nil
        }
        func download(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
            downloads.append(model)
            progress(0.5)
            if downloadFails { throw Failure() }
            installed.insert(model)
            return URL(fileURLWithPath: "/fake/\(model.rawValue)")
        }
        func prepare(_ model: WhisperModel, folder: URL) async throws {
            if prepareFails { throw Failure() }
        }
        func delete(_ model: WhisperModel) throws {
            installed.remove(model)
        }
    }

    func testModelIdentifiers() {
        XCTAssertEqual(WhisperModel.turbo.rawValue, "openai_whisper-large-v3-v20240930_turbo")
        XCTAssertEqual(WhisperModel.base.rawValue, "openai_whisper-base")
        XCTAssertEqual(RecordingSettings.default.whisperModel, WhisperModel.turbo.rawValue)
    }

    func testInstallEndsReady() async {
        let installer = FakeInstaller()
        let manager = WhisperModelManager(installer: installer)
        XCTAssertEqual(manager.state(of: .turbo), .notInstalled)
        await manager.install(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .ready)
        XCTAssertEqual(installer.downloads, [.turbo])
    }

    func testInstallDoesNotDownloadTwice() async {
        let installer = FakeInstaller()
        installer.installed = [.turbo]
        let manager = WhisperModelManager(installer: installer)
        await manager.install(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .ready)
        XCTAssertEqual(installer.downloads, [])
    }

    func testFailuresAreShownAndCanBeRetried() async {
        let installer = FakeInstaller()
        installer.downloadFails = true
        let manager = WhisperModelManager(installer: installer)
        await manager.install(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .failed("no network"))
        installer.downloadFails = false
        installer.prepareFails = true
        await manager.install(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .failed("no network"))
        installer.prepareFails = false
        await manager.install(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .ready)
        XCTAssertEqual(installer.downloads, [.turbo, .turbo], "A finished download is kept when preparing fails")
    }

    func testDelete() async {
        let installer = FakeInstaller()
        installer.installed = [.turbo]
        let manager = WhisperModelManager(installer: installer)
        manager.delete(.turbo)
        XCTAssertEqual(manager.state(of: .turbo), .notInstalled)
    }

    func testModelUsedForTranscription() {
        let installer = FakeInstaller()
        let manager = WhisperModelManager(installer: installer)
        XCTAssertNil(manager.modelForTranscription(preferred: .turbo), "Nothing installed")
        installer.installed = [.base]
        XCTAssertEqual(manager.modelForTranscription(preferred: .turbo), .base)
        installer.installed = [.base, .turbo]
        XCTAssertEqual(manager.modelForTranscription(preferred: .turbo), .turbo)
        XCTAssertEqual(manager.modelForTranscription(preferred: .base), .base)
    }

    func testOnlyUntouchedSettingsMoveToTurbo() {
        var old = RecordingSettings.default
        old.whisperModel = WhisperModel.base.rawValue
        old.modelChosenByUser = false
        XCTAssertEqual(old.movedToTurboIfUntouched().whisperModel, WhisperModel.turbo.rawValue)
        old.modelChosenByUser = true
        XCTAssertEqual(old.movedToTurboIfUntouched().whisperModel, WhisperModel.base.rawValue)
    }

    func testRemovedModelsFallBackToBase() {
        XCTAssertEqual(WhisperModel(setting: "openai_whisper-tiny"), .base)
        XCTAssertEqual(WhisperModel(setting: "openai_whisper-small"), .base)
        XCTAssertEqual(WhisperModel(setting: WhisperModel.turbo.rawValue), .turbo)
    }

    func testNotesNameTheEngine() {
        let result = TranscriptionResult(
            fullText: "Hi", segments: [TranscriptSegment(timestamp: 0, duration: 1, text: "Hi")],
            engineDescription: "Whisper Large v3 Turbo"
        )
        XCTAssertTrue(result.markdownMeetingNotes(recordingName: "a.m4a").contains("**Engine**: Whisper Large v3 Turbo"))
    }
}
