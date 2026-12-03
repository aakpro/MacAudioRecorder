import XCTest
import AVFoundation
import CoreMedia
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P01AcceptanceTests: XCTestCase {

    // MARK: - Pause leaves audio out of the file

    private func makeWriter(_ format: AudioFormat) throws -> ResilientAudioWriter {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("P01_\(UUID().uuidString).\(format.fileExtension)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return try ResilientAudioWriter(
            outputURL: url, format: format, sampleRate: 48_000, channels: 2, fragmentInterval: 1.0
        )
    }

    /// Appends buffers of 1024 frames (21.3 ms each) and returns how many were written.
    @discardableResult
    private func feed(_ writer: ResilientAudioWriter, _ range: Range<Int>) throws -> Int {
        var written = 0
        for index in range {
            let buffer = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
                presentationTime: CMTime(value: Int64(index * 1024), timescale: 48_000)
            ))
            if writer.append(buffer) { written += 1 }
        }
        return written
    }

    func testPausedAudioIsLeftOutOfEveryFormat() async throws {
        for format in AudioFormat.allCases {
            let writer = try makeWriter(format)
            XCTAssertEqual(try feed(writer, 0..<50), 50)
            writer.pause()
            XCTAssertTrue(writer.isPaused)
            XCTAssertEqual(try feed(writer, 50..<150), 0, "Audio must not be written while paused")
            writer.resume()
            XCTAssertFalse(writer.isPaused)
            XCTAssertEqual(try feed(writer, 150..<200), 50)
            XCTAssertEqual(writer.recordedDuration, 2.11, accuracy: 0.1)

            let url = try await writer.finish()
            let seconds = try await AVURLAsset(url: url).load(.duration).seconds
            XCTAssertEqual(seconds, 2.15, accuracy: 0.25, "\(format) must not contain the paused 2.1 s")
        }
    }

    func testTwoPausesAddUp() async throws {
        let writer = try makeWriter(.m4aAAC)
        try feed(writer, 0..<50)
        writer.pause()
        try feed(writer, 50..<150)
        writer.resume()
        try feed(writer, 150..<200)
        writer.pause()
        try feed(writer, 200..<300)
        writer.resume()
        try feed(writer, 300..<350)
        let url = try await writer.finish()
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(seconds, 3.2, accuracy: 0.25)
    }

    func testPauseBeforeTheFirstBuffer() async throws {
        let writer = try makeWriter(.m4aAAC)
        writer.pause()
        XCTAssertEqual(try feed(writer, 0..<20), 0)
        writer.resume()
        XCTAssertEqual(try feed(writer, 20..<120), 100)
        let url = try await writer.finish()
        let seconds = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertEqual(seconds, 2.13, accuracy: 0.25)
    }

    func testPauseAndResumeMayBeCalledTwice() throws {
        let writer = try makeWriter(.m4aAAC)
        try feed(writer, 0..<50)
        writer.pause()
        writer.pause()
        try feed(writer, 50..<100)
        writer.resume()
        writer.resume()
        try feed(writer, 100..<150)
        XCTAssertEqual(writer.recordedDuration, 2.11, accuracy: 0.1)
    }

    func testWithoutPauseTheTimelineIsUnchanged() throws {
        let writer = try makeWriter(.m4aAAC)
        XCTAssertEqual(try feed(writer, 0..<100), 100)
        XCTAssertEqual(writer.recordedDuration, 2.112, accuracy: 0.01)
    }

    // MARK: - Pause, sleep and wake

    func testSleepPauseEndsOnWake() {
        var pause = PauseCoordinator()
        XCTAssertEqual(pause.systemWillSleep(status: .recording), .init(status: .paused, writerAction: .pause))
        XCTAssertEqual(pause.reason, .systemSleep)
        XCTAssertEqual(pause.systemDidWake(status: .paused), .init(status: .recording, writerAction: .resume))
        XCTAssertNil(pause.reason)
    }

    func testUserPauseSurvivesSleepAndWake() {
        var pause = PauseCoordinator()
        XCTAssertEqual(pause.userPaused(status: .recording), .init(status: .paused, writerAction: .pause))
        XCTAssertEqual(pause.systemWillSleep(status: .paused), .init(status: .paused, writerAction: .none))
        XCTAssertEqual(pause.systemDidWake(status: .paused), .init(status: .paused, writerAction: .none))
        XCTAssertEqual(pause.reason, .user)
        XCTAssertEqual(pause.userResumed(status: .paused), .init(status: .recording, writerAction: .resume))
        XCTAssertNil(pause.reason)
    }

    func testWakeDuringRecoveryStillResumes() {
        var pause = PauseCoordinator()
        _ = pause.systemWillSleep(status: .recording)
        XCTAssertEqual(pause.statusAfterRecovery(), .paused)
        XCTAssertEqual(pause.systemDidWake(status: .recovering), .init(status: .recovering, writerAction: .resume))
        XCTAssertEqual(pause.statusAfterRecovery(), .recording)
    }

    func testPauseIsIgnoredWhenNotRecording() {
        for status: RecordingStatus in [.idle, .stopping, .recovering, .error("x")] {
            var pause = PauseCoordinator()
            XCTAssertEqual(pause.userPaused(status: status), .init(status: status, writerAction: .none))
            XCTAssertEqual(pause.systemWillSleep(status: status), .init(status: status, writerAction: .none))
            XCTAssertNil(pause.reason)
        }
    }

    func testResetForgetsTheReason() {
        var pause = PauseCoordinator()
        _ = pause.userPaused(status: .recording)
        pause.reset()
        XCTAssertNil(pause.reason)
        XCTAssertEqual(pause.statusAfterRecovery(), .recording)
    }

    // MARK: - "Selected Apps Only" must never record the whole Mac

    func testSelectedAppsNeverFallBackToTheWholeMac() {
        typealias Capture = AudioCaptureService
        XCTAssertEqual(Capture.resolveTargets(mode: .specificApps, selected: ["a"], running: ["b"]), .noneRunning)
        XCTAssertEqual(Capture.resolveTargets(mode: .specificApps, selected: [], running: ["b"]), .noneRunning)
        XCTAssertEqual(Capture.resolveTargets(mode: .specificApps, selected: ["a", "c"], running: ["c", "b", "a"]), .apps(["a", "c"]))
        XCTAssertEqual(Capture.resolveTargets(mode: .allSystem, selected: ["a"], running: []), .wholeSystem)
    }

    func testMissingTargetAppHasAReadableError() {
        XCTAssertFalse((AudioCaptureError.noTargetAppRunning.errorDescription ?? "").isEmpty)
    }
}
