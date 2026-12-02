import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P04AcceptanceTests: XCTestCase {

    private func segment(_ text: String, _ start: Double, _ end: Double, words: [TranscriptWord]? = nil) -> TranscriptSegment {
        TranscriptSegment(timestamp: start, duration: end - start, text: text, words: words)
    }

    private func allWords(_ cards: [SubtitleCard]) -> [String] {
        cards.flatMap { $0.lines }.joined(separator: " ").split(separator: " ").map(String.init)
    }

    // MARK: - Wrapping

    func testWrapKeepsWordOrder() throws {
        let text = "Please send the new schedule to everybody before the workshop begins."
        let lines = try XCTUnwrap(SubtitleBuilder.wrap(text))
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.joined(separator: " "), text)
        XCTAssertTrue(lines.allSatisfy { $0.count <= 42 })
    }

    func testWrapBalancesTheLines() {
        XCTAssertEqual(
            SubtitleBuilder.wrap("aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj"),
            ["aaaa bbbb cccc dddd eeee", "ffff gggg hhhh iiii jjjj"]
        )
        XCTAssertEqual(SubtitleBuilder.wrap("Short line"), ["Short line"])
    }

    func testWrapRefusesTextThatDoesNotFit() {
        XCTAssertNil(SubtitleBuilder.wrap(Array(repeating: "word", count: 25).joined(separator: " ")))
    }

    // MARK: - Cards

    func testSingleWordSegmentsBecomeTwoCards() {
        let words = [("Welcome", 0.1, 0.3), ("everyone", 0.3, 0.5), ("to", 0.5, 0.7), ("the", 0.7, 0.9), ("meeting.", 0.9, 1.2), ("Let's", 2.2, 2.5), ("start.", 2.5, 2.8)]
        let cards = SubtitleBuilder.build(words.map { segment($0.0, $0.1, $0.2) })
        XCTAssertEqual(cards.map(\.text), ["Welcome everyone to the meeting.", "Let's start."])
    }

    func testPropertiesHoldForManyRandomTranscripts() {
        var seed: UInt64 = 42
        func random(_ range: ClosedRange<Double>) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + (range.upperBound - range.lowerBound) * Double(seed >> 33) / Double(UInt64(1) << 31)
        }
        for _ in 0..<20 {
            var time = 0.0
            var expected: [String] = []
            var segments: [TranscriptSegment] = []
            for index in 0..<40 {
                var words: [TranscriptWord] = []
                let first = time
                for position in 0..<Int(random(1...14)) {
                    let length = Int(random(1...11))
                    let text = String(repeating: "x", count: length) + (random(0...1) > 0.85 ? "." : "")
                    let start = max(0, time + random(-0.2...0.4))
                    let end = start + random(0.02...0.6)
                    words.append(TranscriptWord(text: (position == 0 ? "" : " ") + text, start: start, end: end, probability: 1))
                    expected.append(text)
                    time = end
                }
                segments.append(segment(words.map(\.text).joined(), first, max(time, first + 0.1), words: words))
                if index % 5 == 0 { time += random(0...6) }
            }
            let cards = SubtitleBuilder.build(segments)
            XCTAssertEqual(allWords(cards), expected, "Every word exactly once, in order")
            for (index, card) in cards.enumerated() {
                XCTAssertGreaterThan(card.end, card.start)
                XCTAssertLessThanOrEqual(card.end - card.start, 7.0001)
                XCTAssertLessThanOrEqual(card.lines.count, 2)
                XCTAssertTrue(card.lines.allSatisfy { $0.count <= 42 })
                if index > 0 { XCTAssertGreaterThanOrEqual(card.start, cards[index - 1].end + 0.0799) }
            }
            let errors = SRTLinter.lint(cards).filter { if case .fastReading = $0 { return false }; return true }
            XCTAssertEqual(errors, [])
        }
    }

    func testLongSegmentIsSplitNotTruncated() {
        let words = (1...60).map { "word\($0)" }
        let cards = SubtitleBuilder.build([segment(words.joined(separator: " "), 10, 40)])
        XCTAssertEqual(allWords(cards), words)
        XCTAssertGreaterThan(cards.count, 4)
        XCTAssertLessThanOrEqual(cards.last?.end ?? 99, 40.0001)
    }

    func testContinuationPiecesAreGluedToTheirWord() {
        let words = [
            TranscriptWord(text: " follow", start: 0, end: 0.4, probability: 1),
            TranscriptWord(text: "-up", start: 0.4, end: 0.6, probability: 1),
            TranscriptWord(text: " meeting", start: 0.6, end: 1.1, probability: 1)
        ]
        XCTAssertEqual(SubtitleBuilder.build([segment("follow-up meeting", 0, 1.1, words: words)]).map(\.text), ["follow-up meeting"])
    }

    func testShortCardIsExtendedOnlyIntoSilence() throws {
        let crowded = SubtitleBuilder.build([segment("Yes.", 10, 10.2), segment("Then we continue with the plan.", 10.8, 12.8)])
        XCTAssertEqual(try XCTUnwrap(crowded.first).end, 10.72, accuracy: 0.001)
        let free = SubtitleBuilder.build([segment("Yes.", 10, 10.2), segment("Then we continue with the plan.", 14, 16)])
        XCTAssertEqual(try XCTUnwrap(free.first).end, 11.0, accuracy: 0.001)
    }

    // MARK: - SRT text

    func testTimestampsAreRoundedNotCut() {
        XCTAssertEqual(SubtitleBuilder.timestamp(0.42), "00:00:00,420")
        XCTAssertEqual(SubtitleBuilder.timestamp(3_661.9996), "01:01:02,000")
        XCTAssertEqual(SubtitleBuilder.timestamp(-1), "00:00:00,000")
    }

    func testResultUsesTheBuilderAndEmptyInputGivesNoSubtitles() {
        let segments = [segment("Welcome to the meeting.", 1.5, 3.5)]
        XCTAssertEqual(
            TranscriptionResult(fullText: "x", segments: segments).srtFormat,
            SubtitleBuilder.srt(SubtitleBuilder.build(segments))
        )
        XCTAssertEqual(TranscriptionResult(fullText: "Only text", segments: []).srtFormat, "")
    }

    func testLinterFindsProblems() {
        let srt = """
        1
        00:00:01,000 --> 00:00:03,000
        First card

        2
        00:00:02,500 --> 00:00:04,000
        This line is much longer than forty-two characters, so it is wrong

        3
        00:00:05,000 --> 00:00:15,000
        one
        two
        three

        """
        let issues = SRTLinter.lint(SRTLinter.parse(srt))
        XCTAssertTrue(issues.contains(.overlap(1)))
        XCTAssertTrue(issues.contains(.lineTooLong(2)))
        XCTAssertTrue(issues.contains(.tooManyLines(3)))
        XCTAssertTrue(issues.contains(.tooLong(3)))
    }
}
