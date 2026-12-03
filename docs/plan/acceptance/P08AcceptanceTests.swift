import XCTest
import AVFoundation
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P08AcceptanceTests: XCTestCase {

    private func segment(_ text: String, _ start: Double, _ end: Double, words: [TranscriptWord]? = nil) -> TranscriptSegment {
        TranscriptSegment(timestamp: start, duration: end - start, text: text, words: words)
    }

    /// 0.5 s frames: loud where the closure says so, otherwise a quiet noise floor.
    private func activity(seconds: Int, loud: (Double) -> Bool) -> AudioActivity {
        let levels = (0..<(seconds * 2)).map { loud(Double($0) * 0.5) ? Float(-20) : Float(-50) }
        return AudioActivityAnalyzer.activity(levels: levels, frameDuration: 0.5)
    }

    private struct FakeSpans: SpanTranscribing {
        var answer: @Sendable (Double, Double) throws -> [TranscriptSegment]
        func transcribe(start: Double, end: Double) async throws -> [TranscriptSegment] { try answer(start, end) }
    }

    // MARK: - Activity

    func testLoudFramesAreActive() {
        let activity = activity(seconds: 60) { $0 >= 10 && $0 < 20 }
        XCTAssertEqual(activity.noiseFloor, -50, accuracy: 0.1)
        XCTAssertEqual(activity.activeSeconds, 10, accuracy: 0.01)
    }

    func testDigitalSilenceIsNotSpeech() {
        let activity = AudioActivityAnalyzer.activity(levels: [Float](repeating: -120, count: 90) + [Float](repeating: -80, count: 30), frameDuration: 0.5)
        XCTAssertEqual(activity.activeSeconds, 0, "Nothing below -65 dBFS counts as speech")
    }

    func testFileAnalysis() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("P08_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160_000))
        buffer.frameLength = 160_000
        for frame in 0..<160_000 {
            let loud = frame >= 48_000 && frame < 112_000
            buffer.floatChannelData![0][frame] = Float(sin(Double(frame) * 0.17)) * (loud ? 0.3 : 0.001)
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        let activity = try AudioActivityAnalyzer.analyze(url: url)
        XCTAssertEqual(activity.activeSeconds, 4, accuracy: 0.6)
        XCTAssertEqual(activity.duration, 10, accuracy: 0.6)
    }

    // MARK: - Coverage

    func testHoleInTheTranscriptIsFound() throws {
        let activity = activity(seconds: 120) { $0 < 100 }
        let report = TranscriptCoverage.report(activity: activity, segments: [segment("a b c", 0, 30), segment("d e f", 62, 100)])
        XCTAssertEqual(report.coverage, 0.68, accuracy: 0.02)
        XCTAssertEqual(report.gaps.count, 1)
        XCTAssertEqual(try XCTUnwrap(report.gaps.first).lowerBound, 30, accuracy: 0.6)
        XCTAssertEqual(try XCTUnwrap(report.gaps.first).upperBound, 62, accuracy: 0.6)
    }

    func testSilenceAndShortPausesAreNotGaps() {
        let activity = activity(seconds: 120) { $0 < 60 }
        let report = TranscriptCoverage.report(activity: activity, segments: [segment("a", 0, 30), segment("b", 36, 60)])
        XCTAssertEqual(report.gaps.count, 0, "6 s is too short and the silent minute is not speech")
        XCTAssertEqual(TranscriptCoverage.report(activity: self.activity(seconds: 10) { _ in false }, segments: []).coverage, 1)
    }

    func testStretchedSegmentDoesNotHideAGap() {
        let activity = activity(seconds: 60) { $0 < 50 }
        let words = [TranscriptWord(text: " Hello", start: 1, end: 2, probability: 1), TranscriptWord(text: " there", start: 48, end: 49.5, probability: 1)]
        let report = TranscriptCoverage.report(activity: activity, segments: [segment("Hello there", 1, 49.5, words: words)])
        XCTAssertEqual(report.gaps.count, 1, "Coverage follows the words, not the segment")
    }

    // MARK: - Guard

    func testGuardFillsTheHoleInTimeOrder() async {
        let activity = activity(seconds: 120) { $0 < 100 }
        let guarded = await CoverageGuard.fill(
            segments: [segment("First part.", 0, 30), segment("Last part.", 62, 100)], activity: activity,
            using: FakeSpans { start, end in
                XCTAssertEqual(start, 28, accuracy: 0.6, "2 s of padding")
                XCTAssertEqual(end, 64, accuracy: 0.6)
                return [
                    TranscriptSegment(timestamp: 28.2, duration: 1, text: "First part again."),
                    TranscriptSegment(timestamp: 31, duration: 30, text: "Recovered words here.")
                ]
            }
        )
        XCTAssertEqual(guarded.segments.map(\.text), ["First part.", "Recovered words here.", "Last part."], "Padding must not duplicate text")
        XCTAssertEqual(guarded.recoveredGaps, 1)
        XCTAssertEqual(guarded.report.gaps.count, 0)
    }

    func testGuardLeavesAVisiblePlaceholder() async throws {
        let activity = activity(seconds: 120) { $0 < 100 }
        let answers: [@Sendable (Double, Double) throws -> [TranscriptSegment]] = [
            { _, _ in [] },
            { _, _ in throw CancellationError() },
            { _, _ in [TranscriptSegment(timestamp: 35, duration: 5, text: "Thank you for watching.")] }
        ]
        for answer in answers {
            let guarded = await CoverageGuard.fill(
                segments: [segment("First part.", 0, 30), segment("Last part.", 62, 100)], activity: activity, using: FakeSpans(answer: answer)
            )
            XCTAssertEqual(guarded.segments.count, 3)
            let gap = guarded.segments[1]
            XCTAssertEqual(gap.isGap, true)
            XCTAssertEqual(gap.timestamp, 30, accuracy: 0.6)
            XCTAssertEqual(guarded.recoveredGaps, 0)
            XCTAssertFalse(SubtitleBuilder.build(guarded.segments).contains { $0.text.contains("not transcribed") }, "Placeholders stay out of subtitles")
            XCTAssertTrue(TranscriptFormatter.plainText(guarded.segments).contains("not transcribed"))
        }
    }

    func testNotesShowTheCoverage() {
        let result = TranscriptionResult(
            fullText: "Hi", segments: [TranscriptSegment(timestamp: 0, duration: 1, text: "Hi")], coverage: 0.934
        )
        XCTAssertTrue(result.markdownMeetingNotes(recordingName: "a.m4a").contains("**Speech transcribed**: 93%"))
    }
}
