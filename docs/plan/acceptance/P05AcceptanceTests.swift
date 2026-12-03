import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P05AcceptanceTests: XCTestCase {

    private func segment(_ text: String, _ start: Double, _ duration: Double, language: String? = nil, words: [TranscriptWord]? = nil) -> TranscriptSegment {
        TranscriptSegment(timestamp: start, duration: duration, text: text, languageCode: language, words: words)
    }

    // MARK: - Text cleanup

    func testCleanText() {
        let cases: [(String, String)] = [
            ("[inaudible] So the budget", "So the budget"),
            ("(laughing) that is good", "That is good"),
            (">> Looking at the next item", "Looking at the next item"),
            ("- I agree", "I agree"),
            ("Merge the (PR) for (v2) today", "Merge the (PR) for (v2) today"),
            ("[BLANK_AUDIO]", ""),
            ("(speaking in foreign language)", ""),
            ("we we we we need a plan", "We need a plan"),
            ("in the end in the end in the end we agreed", "In the end we agreed"),
            ("No no, that is fine", "No no, that is fine"),
            ("iOS build is green", "iOS build is green"),
            ("okay let us start", "Okay let us start"),
            ("<|de|>Das ist gut", "Das ist gut"),
            ("سلام حال شما", "سلام حال شما"),
            (" ♪ ", "")
        ]
        for (input, expected) in cases {
            XCTAssertEqual(TranscriptPostProcessor.cleanText(input), expected, "input: \(input)")
        }
    }

    func testHallucinatedSegmentsAreDroppedButRealSpeechStays() {
        let texts = [
            "Sous-titrage Société Radio-Canada", "Thank you for watching.", "Untertitel im Auftrag des ZDF für funk, 2017",
            "Please subscribe to the channel!", "Thank you.", "Thank you for watching the demo with us today."
        ]
        let out = TranscriptPostProcessor.process(texts.enumerated().map { segment($1, Double($0) * 3, 2) })
        XCTAssertEqual(out.map(\.text), ["Thank you.", "Thank you for watching the demo with us today."])
    }

    func testRepeatedSegmentsAreCollapsed() {
        func run(_ texts: [String]) -> [String] {
            TranscriptPostProcessor.process(texts.enumerated().map { segment($1, Double($0) * 3, 2) }).map(\.text)
        }
        XCTAssertEqual(run(["The numbers are final.", "The numbers are final."]), ["The numbers are final."])
        XCTAssertEqual(run(["Yes.", "Yes."]), ["Yes.", "Yes."], "People do say yes twice")
        XCTAssertEqual(run(["Yes.", "Yes.", "Yes.", "Yes."]), ["Yes.", "Yes."])
        XCTAssertEqual(run(["We are done.", "Next topic please.", "We are done."]), ["We are done.", "Next topic please.", "We are done."])
    }

    func testWordTimingsAreKeptOnlyWhenTheTextDidNotChange() {
        let words = [TranscriptWord(text: " Hello", start: 0, end: 1, probability: 1)]
        let out = TranscriptPostProcessor.process([
            segment("Hello", 0, 1, words: words),
            segment(">> Hello again team", 2, 1, words: words)
        ])
        XCTAssertEqual(out.map(\.text), ["Hello", "Hello again team"])
        XCTAssertNotNil(out[0].words)
        XCTAssertNil(out[1].words)
    }

    // MARK: - Languages

    private let english = "We should review the budget before the launch in March."
    private let german = "Wir müssen den Bericht noch heute abschließen."
    private let farsi = "سلام، حال شما چطور است؟ امروز جلسه داریم."

    func testMixedMeetingIsLabelledByDuration() {
        let out = LanguageAnalyzer.annotate([segment(english, 0, 72), segment(german, 72, 28)])
        XCTAssertEqual(out.map(\.languageCode), ["en", "de"])
        let shares = LanguageAnalyzer.shares(out)
        XCTAssertEqual(shares.map(\.code), ["en", "de"])
        XCTAssertEqual(shares[0].fraction, 0.72, accuracy: 0.001)
        XCTAssertEqual(LanguageAnalyzer.label(shares), "English 72% · German 28%")
    }

    func testFarsiIsDetectedByScript() {
        let out = LanguageAnalyzer.annotate([segment(farsi, 0, 5)])
        XCTAssertEqual(out.first?.languageCode, "fa")
        XCTAssertEqual(LanguageAnalyzer.label(LanguageAnalyzer.shares(out)), "Farsi")
    }

    func testShortSegmentsFollowTheirNeighbours() {
        let out = LanguageAnalyzer.annotate([
            segment("Okay.", 0, 1), segment(german, 1, 4), segment("Yes okay", 5, 1), segment(english, 6, 4), segment("Ja genau", 10, 1)
        ])
        XCTAssertEqual(out.map(\.languageCode), ["de", "de", "de", "en", "en"])
    }

    func testOneBadSegmentDoesNotChangeTheLabel() {
        var segments = (0..<10).map { segment(english, Double($0) * 5, 5) }
        segments.append(segment(german, 50, 2))
        XCTAssertEqual(LanguageAnalyzer.label(LanguageAnalyzer.shares(LanguageAnalyzer.annotate(segments))), "English")
        XCTAssertEqual(LanguageAnalyzer.label([]), "Unknown")
    }

    // MARK: - Plain transcript

    func testPlainTranscriptHasParagraphsTimesAndLanguageMarks() {
        let text = TranscriptFormatter.plainText([
            segment("Good morning.", 0, 2, language: "en"),
            segment("Let us start.", 2.5, 2, language: "en"),
            segment("After a pause.", 10, 2, language: "en"),
            segment("Jetzt auf Deutsch.", 12.2, 2, language: "de")
        ])
        XCTAssertEqual(text, """
        [00:00:00] Good morning. Let us start.

        [00:00:10] After a pause.

        [00:00:12] (DE) Jetzt auf Deutsch.

        """)
        XCTAssertEqual(TranscriptFormatter.plainText([]), "")
    }

    func testLongSpeechIsSplitAboutEveryMinute() {
        let text = TranscriptFormatter.plainText((0..<30).map { segment("Sentence \($0).", Double($0) * 5, 5) })
        XCTAssertEqual(text.components(separatedBy: "\n\n").filter { !$0.isEmpty }.count, 3)
        XCTAssertTrue(text.contains("[00:01:00] Sentence 12."))
    }
}
