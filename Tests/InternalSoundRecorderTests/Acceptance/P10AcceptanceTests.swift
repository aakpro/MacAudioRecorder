import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P10AcceptanceTests: XCTestCase {

    private func segment(_ text: String, _ start: Double, _ duration: Double = 5) -> TranscriptSegment {
        TranscriptSegment(timestamp: start, duration: duration, text: text)
    }

    private final class FakeModel: NotesModel, @unchecked Sendable {
        let maxChunkCharacters: Int
        private let lock = NSLock()
        private var seen: [String] = []
        private let answer: @Sendable (String) throws -> ChunkNotes
        init(maxChunkCharacters: Int = 10_000, answer: @escaping @Sendable (String) throws -> ChunkNotes) {
            self.maxChunkCharacters = maxChunkCharacters
            self.answer = answer
        }
        var prompts: [String] { lock.withLock { seen } }
        func summarize(chunk: String, languageCode: String) async throws -> ChunkNotes {
            lock.withLock { seen.append(chunk) }
            return try answer(chunk)
        }
        func condense(_ bullets: [String], to maximum: Int, languageCode: String) async throws -> [String] {
            Array(bullets.prefix(maximum))
        }
    }

    // MARK: - Chunks

    func testChunksRespectTheLimitAndCarryMarkers() {
        let segments = (0..<40).map { segment("Sentence number \($0) about the release.", Double($0) * 10) }
        let chunks = NotesChunker.chunks(segments, markers: [MarkerItem(timestamp: 205, label: "Budget")], maxCharacters: 600)
        XCTAssertGreaterThan(chunks.count, 2)
        XCTAssertTrue(chunks.allSatisfy { $0.text.count <= 600 })
        XCTAssertEqual(chunks.filter { $0.text.contains("Budget") }.count, 1)
        for index in 0..<40 {
            XCTAssertTrue(chunks.contains { $0.text.contains("Sentence number \(index) ") }, "Segment \(index) is missing")
        }
        XCTAssertTrue(chunks[0].text.hasPrefix("[00:00] Sentence number 0 "))
    }

    func testOneHugeSegmentIsStillSplit() {
        let huge = segment(Array(repeating: "word", count: 600).joined(separator: " "), 0, 60)
        XCTAssertTrue(NotesChunker.chunks([huge], markers: [], maxCharacters: 500).allSatisfy { $0.text.count <= 500 })
    }

    // MARK: - Generator

    func testNotesAreMergedInOrderWithoutDuplicates() async {
        let model = FakeModel(maxChunkCharacters: 120) { chunk in
            ChunkNotes(
                summary: [chunk.contains("alpha") ? "Alpha was discussed" : "Beta was discussed"], decisions: ["Ship on Friday"],
                actionItems: [], openQuestions: [], topics: []
            )
        }
        let outcome = await MeetingNotesGenerator(model: model).generate(
            segments: [segment("We talk about alpha for a long time in this part of the meeting today.", 0), segment("Then we talk about beta for a long time in that part of the meeting.", 60)],
            markers: [], languageCode: "en"
        )
        guard case .notes(let notes) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(notes.summary, ["Alpha was discussed", "Beta was discussed"])
        XCTAssertEqual(notes.decisions, ["Ship on Friday"])
    }

    func testInventedOwnersAndTimesAreRemoved() async {
        let model = FakeModel { _ in
            ChunkNotes(
                summary: ["s"], decisions: [],
                actionItems: [
                    NotesActionItem(task: "Write the migration", owner: "Sara", timestamp: 4),
                    NotesActionItem(task: "Call the customer", owner: "Bob", timestamp: 9_999)
                ],
                openQuestions: [], topics: [NotesTopic(title: "Migration", timestamp: 2), NotesTopic(title: "Nowhere", timestamp: 8_000)]
            )
        }
        let outcome = await MeetingNotesGenerator(model: model).generate(
            segments: [segment("Sara will write the migration and somebody calls the customer.", 0, 20)], markers: [], languageCode: "en"
        )
        guard case .notes(let notes) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(notes.actionItems, [
            NotesActionItem(task: "Write the migration", owner: "Sara", timestamp: 4),
            NotesActionItem(task: "Call the customer", owner: nil, timestamp: nil)
        ])
        XCTAssertEqual(notes.topics, [NotesTopic(title: "Migration", timestamp: 2)])
    }

    func testTooLargeChunksAreSplitAndRetried() async {
        let model = FakeModel(maxChunkCharacters: 4_000) { chunk in
            if chunk.count > 900 { throw NotesModelError.contextTooLarge }
            return ChunkNotes(summary: ["part"], decisions: [], actionItems: [], openQuestions: [], topics: [])
        }
        let outcome = await MeetingNotesGenerator(model: model).generate(
            segments: (0..<40).map { segment("Sentence number \($0) about the release.", Double($0) * 10) }, markers: [], languageCode: "en"
        )
        guard case .notes(let notes) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(notes.skippedRanges, [])
        XCTAssertGreaterThan(model.prompts.count, 2)
    }

    func testRefusedPartsAreListedNotHidden() async {
        let model = FakeModel(maxChunkCharacters: 120) { chunk in
            if chunk.contains("refuse") { throw NotesModelError.refused }
            return ChunkNotes(summary: ["fine"], decisions: [], actionItems: [], openQuestions: [], topics: [])
        }
        let outcome = await MeetingNotesGenerator(model: model).generate(
            segments: [segment("Please refuse this long part of the meeting because it is sensitive.", 0, 30), segment("This part of the meeting is completely fine and can be summarized.", 60, 30)],
            markers: [], languageCode: "en"
        )
        guard case .notes(let notes) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(notes.skippedRanges.count, 1)
    }

    func testNothingUsableMeansAReasonNotFakeNotes() async {
        let model = FakeModel { _ in throw NotesModelError.unavailable("Apple Intelligence is off") }
        let outcome = await MeetingNotesGenerator(model: model).generate(segments: [segment("Hello everyone.", 0)], markers: [], languageCode: "en")
        XCTAssertEqual(outcome, .unavailable(reason: "Apple Intelligence is off"))
        let empty = await MeetingNotesGenerator(model: model).generate(segments: [], markers: [], languageCode: "en")
        XCTAssertEqual(empty, .unavailable(reason: "No speech was transcribed."))
    }

    // MARK: - Markdown

    private let header = NotesHeader(
        recordingName: "a.m4a", recordedAt: Date(timeIntervalSince1970: 1_796_043_731), duration: 3_661, languages: "English",
        engine: "Whisper Large v3 Turbo", coverage: 0.97
    )

    func testMarkdownWithNotes() throws {
        let notes = MeetingNotes(
            summary: ["Release moves to Wednesday"], decisions: ["Keep the old endpoint"],
            actionItems: [NotesActionItem(task: "Write the migration", owner: "Sara", timestamp: 64), NotesActionItem(task: "Call the customer", owner: nil, timestamp: nil)],
            openQuestions: ["Who owns the script?"], topics: [NotesTopic(title: "Release", timestamp: 5)], skippedRanges: [120...150]
        )
        let markdown = NotesRenderer.markdown(
            header: header, outcome: .notes(notes), segments: [segment("Hello everyone.", 0)], markers: [MarkerItem(timestamp: 1, label: "Start")]
        )
        for expected in [
            "# Meeting Notes — a.m4a", "**Duration**: 61m 1s", "**Languages**: English", "**Engine**: Whisper Large v3 Turbo", "**Speech transcribed**: 97%",
            "## Summary", "- Release moves to Wednesday", "## Decisions", "- Keep the old endpoint", "## Action items",
            "- [ ] Write the migration — Sara [01:04]", "- [ ] Call the customer\n", "## Open questions", "- Who owns the script?",
            "## Topics", "- [00:05] Release", "## Markers", "- **[00:01]** Start", "Not summarized: [02:00–02:30]",
            "<summary>Full transcript</summary>", "[00:00:00] Hello everyone."
        ] {
            XCTAssertTrue(markdown.contains(expected), "missing: \(expected)")
        }
        let summary = try XCTUnwrap(markdown.range(of: "## Summary"))
        let transcript = try XCTUnwrap(markdown.range(of: "<summary>Full transcript</summary>"))
        XCTAssertLessThan(summary.lowerBound, transcript.lowerBound)
    }

    func testMarkdownWithoutNotesSaysWhyAndKeepsTheTranscript() {
        let markdown = NotesRenderer.markdown(
            header: header, outcome: .unavailable(reason: "Needs macOS 26 or later."), segments: [segment("Hello everyone.", 0)], markers: []
        )
        XCTAssertTrue(markdown.contains("No AI summary: Needs macOS 26 or later."))
        XCTAssertTrue(markdown.contains("[00:00:00] Hello everyone."))
        XCTAssertFalse(markdown.contains("## Summary"))
        XCTAssertFalse(markdown.contains("## Decisions"))
    }
}
