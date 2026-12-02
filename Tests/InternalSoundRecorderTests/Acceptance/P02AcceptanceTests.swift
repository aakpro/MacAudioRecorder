import XCTest
import WhisperKit
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P02AcceptanceTests: XCTestCase {

    func testFirstTokenRuleIsOffAndTheOtherGuardsStay() {
        let options = WhisperDecoding.makeOptions(language: nil)
        XCTAssertNil(options.firstTokenLogProbThreshold, "The default of -1.5 drops whole 30 s windows")
        XCTAssertEqual(options.logProbThreshold, -1.0)
        XCTAssertEqual(options.compressionRatioThreshold, 2.4)
        XCTAssertEqual(options.temperatureFallbackCount, 5)
        XCTAssertTrue(options.wordTimestamps)
        XCTAssertTrue(options.skipSpecialTokens)
        XCTAssertNil(options.promptTokens)
        XCTAssertNil(options.chunkingStrategy)
    }

    func testLanguageIsDetectedUnlessTheUserChoseOne() {
        for choice: String? in [nil, "", "auto"] {
            let options = WhisperDecoding.makeOptions(language: choice)
            XCTAssertNil(options.language)
            XCTAssertTrue(options.detectLanguage)
        }
        let german = WhisperDecoding.makeOptions(language: "de-DE")
        XCTAssertEqual(german.language, "de")
        XCTAssertFalse(german.detectLanguage)
    }

    func testSegmentsKeepWordsAndGetARealConfidence() throws {
        let words = [
            WordTiming(word: " Let", tokens: [], start: 1.0, end: 1.2, probability: 0.9),
            WordTiming(word: " us", tokens: [], start: 1.2, end: 1.5, probability: 0.8)
        ]
        let segment = TranscriptionSegment(
            start: 1.0, end: 2.5, text: "<|0.00|> Let us<|1.50|>", avgLogprob: -0.5, words: words
        )
        let mapped = WhisperDecoding.mapSegments([segment])
        XCTAssertEqual(mapped.count, 1)
        let first = try XCTUnwrap(mapped.first)
        XCTAssertEqual(first.text, "Let us")
        XCTAssertEqual(first.timestamp, 1.0, accuracy: 0.001)
        XCTAssertEqual(first.duration, 1.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(first.confidence), 0.6065, accuracy: 0.001)
        XCTAssertEqual(first.words?.map(\.text), [" Let", " us"], "Keep the leading space: it marks a new word")
        XCTAssertNil(first.languageCode, "WhisperKit's result language is unreliable and must not be copied")
    }

    func testEmptySegmentsAreDroppedAndMissingWordsStayNil() {
        let mapped = WhisperDecoding.mapSegments([
            TranscriptionSegment(start: 0, end: 1, text: "<|de|><|0.00|>"),
            TranscriptionSegment(start: 1, end: 2, text: " Hallo ")
        ])
        XCTAssertEqual(mapped.map(\.text), ["Hallo"])
        XCTAssertNil(mapped.first?.words)
    }

    func testConfidenceStaysBetweenZeroAndOne() {
        XCTAssertEqual(WhisperDecoding.confidence(fromAvgLogprob: 0), 1)
        XCTAssertEqual(WhisperDecoding.confidence(fromAvgLogprob: 3), 1)
        XCTAssertEqual(WhisperDecoding.confidence(fromAvgLogprob: -100), 0, accuracy: 0.0001)
    }

    func testWordsSurviveEncodingAndOldDataStillDecodes() throws {
        let segment = TranscriptSegment(
            timestamp: 1, duration: 1, text: "Hi",
            words: [TranscriptWord(text: " Hi", start: 1, end: 2, probability: 0.5)]
        )
        let decoded = try JSONDecoder().decode(TranscriptSegment.self, from: JSONEncoder().encode(segment))
        XCTAssertEqual(decoded, segment)
        let old = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","timestamp":1,"duration":2,"text":"Old"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(TranscriptSegment.self, from: old).words)
    }
}
