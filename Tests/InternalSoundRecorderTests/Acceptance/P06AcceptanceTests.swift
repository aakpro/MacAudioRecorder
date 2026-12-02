import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P06AcceptanceTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "P06_\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testSettingsSurviveARelaunch() {
        var settings = RecordingSettings.default
        settings.language = .german
        settings.whisperModel = "openai_whisper-small"
        settings.modelChosenByUser = true
        settings.microphoneVolume = 1.4
        settings.includeMicrophone = false
        settings.targetMode = .specificApps
        settings.targetAppBundleIDs = ["us.zoom.xos"]
        settings.saveDirectory = URL(fileURLWithPath: "/tmp/somewhere", isDirectory: true)
        SettingsStore(defaults: defaults).save(settings)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), settings)
    }

    func testFirstLaunchUsesDefaults() {
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), .default)
        XCTAssertEqual(RecordingSettings.default.language, .auto)
        XCTAssertFalse(RecordingSettings.default.modelChosenByUser)
    }

    func testOldOrDamagedDataNeverLosesTheRest() {
        let json = #"{"microphoneVolume":0.5,"audioFormat":"no such format","language":"xx","somethingNew":true}"#
        defaults.set(Data(json.utf8), forKey: SettingsStore.defaultKey)
        let loaded = SettingsStore(defaults: defaults).load()
        XCTAssertEqual(loaded.microphoneVolume, 0.5)
        XCTAssertEqual(loaded.audioFormat, RecordingSettings.default.audioFormat)
        XCTAssertEqual(loaded.language, .auto)
        defaults.set(Data("not json".utf8), forKey: SettingsStore.defaultKey)
        XCTAssertEqual(SettingsStore(defaults: defaults).load(), .default)
    }

    func testLanguageChoices() {
        XCTAssertEqual(TranscriptionLanguage.allCases, [.auto, .english, .german, .farsi])
        XCTAssertNil(TranscriptionLanguage.auto.whisperCode)
        XCTAssertEqual(TranscriptionLanguage.english.whisperCode, "en")
        XCTAssertEqual(TranscriptionLanguage.german.whisperCode, "de")
        XCTAssertEqual(TranscriptionLanguage.farsi.whisperCode, "fa")
    }

    func testFileNamesAndDatesUseTheStartInLocalTime() throws {
        let berlin = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let start = Date(timeIntervalSince1970: 1_796_043_731) // 2026-11-30 14:02:11 in Berlin
        XCTAssertEqual(RecordingNaming.baseName(start: start, timeZone: berlin), "SystemRecording_2026-11-30_14-02-11")
        XCTAssertEqual(RecordingNaming.displayDate(start, timeZone: berlin), "2026-11-30 14:02 (UTC+01:00)")
    }

    func testNotesShowTheStartOfTheRecording() {
        let start = Date(timeIntervalSince1970: 1_796_043_731)
        let result = TranscriptionResult(fullText: "Hi", segments: [TranscriptSegment(timestamp: 0, duration: 1, text: "Hi")])
        let notes = result.markdownMeetingNotes(recordingName: "a.m4a", recordedAt: start)
        XCTAssertTrue(notes.contains("**Date**: \(RecordingNaming.displayDate(start))"))
        XCTAssertFalse(result.markdownMeetingNotes(recordingName: "a.m4a").contains("**Date**"), "No invented date")
    }
}
