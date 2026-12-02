import XCTest
@testable import InternalSoundRecorderCore

final class RecordingSessionTests: XCTestCase {

    func testRecordingItemFormatting() {
        let item1 = RecordingItem(
            url: URL(fileURLWithPath: "/tmp/sample.m4a"),
            createdAt: Date(),
            duration: 65, // 1 min 5 sec
            fileSize: 1024 * 1024 * 5, // 5 MB
            format: .m4aAAC
        )

        XCTAssertEqual(item1.filename, "sample.m4a")
        XCTAssertEqual(item1.formattedDuration, "01:05")
        XCTAssertTrue(item1.formattedSize.contains("MB") || item1.formattedSize.contains("5"))

        let item2 = RecordingItem(
            url: URL(fileURLWithPath: "/tmp/long.m4a"),
            createdAt: Date(),
            duration: 3665, // 1 hour 1 min 5 sec
            fileSize: 1024 * 500,
            format: .m4aAAC
        )

        XCTAssertEqual(item2.formattedDuration, "01:01:05")
    }

    func testRecordingSettingsDefaultValues() {
        let settings = RecordingSettings.default
        XCTAssertEqual(settings.sampleRate, 48000.0)
        XCTAssertEqual(settings.channelCount, 2)
        XCTAssertEqual(settings.audioFormat, .m4aAAC)
        XCTAssertEqual(settings.fragmentIntervalSeconds, 2.0)
        XCTAssertEqual(settings.aacBitRate, 256000)
        XCTAssertTrue(settings.saveDirectory.path.contains("InternalSoundRecordings"))
    }

    func testRecordingStatusProperties() {
        XCTAssertFalse(RecordingStatus.idle.isRecordingOrPaused)
        XCTAssertTrue(RecordingStatus.recording.isRecordingOrPaused)
        XCTAssertTrue(RecordingStatus.paused.isRecordingOrPaused)
        XCTAssertTrue(RecordingStatus.recovering.isRecordingOrPaused)
        XCTAssertFalse(RecordingStatus.stopping.isRecordingOrPaused)
        XCTAssertFalse(RecordingStatus.error("Something went wrong").isRecordingOrPaused)
    }

    func testRecordingSettingsRoundTripWithoutPreferOnDeviceRecognition() throws {
        var settings = RecordingSettings.default
        settings.includeMicrophone = false
        settings.targetMode = .specificApps
        settings.targetAppBundleIDs = ["com.microsoft.teams2"]

        let data = try JSONEncoder().encode(settings)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("preferOnDeviceRecognition"))

        let decoded = try JSONDecoder().decode(RecordingSettings.self, from: data)
        XCTAssertFalse(decoded.includeMicrophone)
        XCTAssertEqual(decoded.targetMode, .specificApps)
        XCTAssertEqual(decoded.targetAppBundleIDs, ["com.microsoft.teams2"])
    }

    func testRecordingQualityRoundTrip() throws {
        var settings = RecordingSettings.default
        XCTAssertEqual(settings.quality, .music)

        settings.quality = .meeting
        XCTAssertEqual(settings.channelCount, 1)
        XCTAssertEqual(settings.aacBitRate, 96_000)

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(RecordingSettings.self, from: data)
        XCTAssertEqual(decoded.quality, .meeting)
        XCTAssertEqual(decoded.channelCount, 1)
        XCTAssertEqual(decoded.aacBitRate, 96_000)
    }

    func testFreshSettingsStoreLeavesRecentRecordingsUntouched() throws {
        let suite = "P06_Recent_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let recentKey = "com.internalsoundrecorder.recent_recordings"
        let sentinel = Data("[\"sentinel\"]".utf8)
        defaults.set(sentinel, forKey: recentKey)

        let store = SettingsStore(defaults: defaults)
        _ = store.load()
        store.save(.default)

        XCTAssertEqual(defaults.data(forKey: recentKey), sentinel)
    }
}
