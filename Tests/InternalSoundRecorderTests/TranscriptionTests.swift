import XCTest
@testable import InternalSoundRecorderCore

final class TranscriptionTests: XCTestCase {

    func testTranscriptionResultSRTFormatting() {
        let segments = [
            TranscriptSegment(timestamp: 1.5, duration: 2.0, text: "Welcome to the meeting."),
            TranscriptSegment(timestamp: 4.0, duration: 3.5, text: "Let's review the quarterly metrics.")
        ]
        let result = TranscriptionResult(
            fullText: "Welcome to the meeting. Let's review the quarterly metrics.",
            segments: segments
        )

        let srt = result.srtFormat
        XCTAssertTrue(srt.contains("1\n"))
        XCTAssertTrue(srt.contains("00:00:01,500 --> 00:00:03,500"))
        XCTAssertTrue(srt.contains("Welcome to the meeting."))
        XCTAssertTrue(srt.contains("2\n"))
        XCTAssertTrue(srt.contains("00:00:04,000 --> 00:00:07,500"))
    }

    func testRightToLeftCardKeepsWordOrder() {
        let rtlText = "سلام دوستان وقت بخیر جلسه را شروع می‌کنیم"
        let cards = SubtitleBuilder.build([TranscriptSegment(timestamp: 1.0, duration: 3.0, text: rtlText)])
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.text, rtlText)
    }

    func testSixtyCharacterSingleWordBecomesOneCard() {
        let longWord = String(repeating: "a", count: 60)
        let cards = SubtitleBuilder.build([TranscriptSegment(timestamp: 0.0, duration: 2.0, text: longWord)])
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.lines, [longWord])
    }

    func testCleaningPreservesTimesAndIDs() {
        let id = UUID()
        let seg = TranscriptSegment(id: id, timestamp: 12.5, duration: 3.25, text: ">> [inaudible] hello world")
        let out = TranscriptPostProcessor.process([seg])
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out.first?.id, id)
        XCTAssertEqual(out.first?.timestamp, 12.5)
        XCTAssertEqual(out.first?.duration, 3.25)
    }

    func testHallucinationsOnlyTranscriptBecomesEmpty() {
        let segs = [
            TranscriptSegment(timestamp: 0, duration: 2, text: "Thank you for watching."),
            TranscriptSegment(timestamp: 2, duration: 2, text: "Sous-titrage Société Radio-Canada"),
            TranscriptSegment(timestamp: 4, duration: 2, text: "[BLANK_AUDIO]")
        ]
        XCTAssertTrue(TranscriptPostProcessor.process(segs).isEmpty)
    }

    func testMarkdownMeetingNotesWithMarkers() {
        let markers = [
            MarkerItem(timestamp: 10, label: "Quarterly Target"),
            MarkerItem(timestamp: 60, label: "Decision reached")
        ]
        let segments = [
            TranscriptSegment(timestamp: 5, duration: 15, text: "Discussion about our target for Q4."),
            TranscriptSegment(timestamp: 55, duration: 10, text: "Everyone agrees to proceed.")
        ]
        let result = TranscriptionResult(fullText: "All text", segments: segments)

        let notes = result.markdownMeetingNotes(
            recordingName: "Quarterly_Review.m4a",
            markers: markers,
            audioDuration: 75.0,
            languageName: "English (US)"
        )

        XCTAssertTrue(notes.contains("# Meeting Notes — Quarterly_Review.m4a"))
        XCTAssertTrue(notes.contains("## 📍 Key Discussion Markers"))
        XCTAssertTrue(notes.contains("**[00:10]** Quarterly Target"))
        XCTAssertTrue(notes.contains("**[01:00]** Decision reached"))
        XCTAssertTrue(notes.contains("## 📝 Full Meeting Transcript"))
        XCTAssertTrue(notes.contains("Discussion about our target for Q4."))
        XCTAssertTrue(notes.contains("**Duration**: 1m 15s"))
        XCTAssertTrue(notes.contains("**Language**: English (US)"))
    }

    func testMeetingNotesResilienceWhenAudioIsSilent() {
        let markers = [
            MarkerItem(timestamp: 5, label: "Silent Bookmark")
        ]
        let result = TranscriptionResult(fullText: "", segments: [])
        let notes = result.markdownMeetingNotes(recordingName: "Silent_Call.m4a", markers: markers)

        // Notes must be exported without crashing even if speech is completely silent!
        XCTAssertTrue(notes.contains("# Meeting Notes — Silent_Call.m4a"))
        XCTAssertTrue(notes.contains("**[00:05]** Silent Bookmark"))
        XCTAssertTrue(notes.contains("No spoken dialogue was detected"))
    }

    func testExportCompanionArtifactsStandardFileNaming() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ISR_ArtifactTests_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let audioURL = tempDir.appendingPathComponent("Meeting_2026-10-29.m4a")
        try Data("mock audio data".utf8).write(to: audioURL)

        let service = SpeechTranscriptionService()
        let segments = [
            TranscriptSegment(timestamp: 0.5, duration: 2.0, text: "Good morning team.")
        ]
        let result = TranscriptionResult(fullText: "Good morning team.", segments: segments)

        let (srtURL, notesURL, txtURL) = try service.exportCompanionArtifacts(
            for: audioURL,
            result: result,
            markers: [MarkerItem(timestamp: 1.0, label: "Introduction")],
            audioDuration: 2.5
        )

        // Check standard naming for media player auto-loading
        XCTAssertNotNil(srtURL)
        XCTAssertEqual(srtURL?.lastPathComponent, "Meeting_2026-10-29.srt")
        XCTAssertEqual(notesURL.lastPathComponent, "Meeting_2026-10-29_Notes.md")
        XCTAssertEqual(txtURL?.lastPathComponent, "Meeting_2026-10-29_Transcript.txt")

        // Verify file contents exist on disk
        XCTAssertTrue(FileManager.default.fileExists(atPath: srtURL!.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: notesURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: txtURL!.path))

        let notesContent = try String(contentsOf: notesURL)
        XCTAssertTrue(notesContent.contains("Introduction"))
        XCTAssertTrue(notesContent.contains("Good morning team."))
    }

    @MainActor
    func testProgressAfterReadyIsIgnoredAndConcurrentInstallsDownloadOnce() async throws {
        final class SlowInstaller: WhisperModelInstalling, @unchecked Sendable {
            var downloads = 0
            var lateProgress: (@Sendable (Double) -> Void)?

            func installedFolder(for model: WhisperModel) -> URL? { nil }
            func download(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
                downloads += 1
                lateProgress = progress
                progress(0.4)
                try? await Task.sleep(nanoseconds: 30_000_000)
                progress(0.9)
                return URL(fileURLWithPath: "/fake/\(model.rawValue)")
            }
            func prepare(_ model: WhisperModel, folder: URL) async throws {}
            func delete(_ model: WhisperModel) throws {}
        }

        let installer = SlowInstaller()
        let manager = WhisperModelManager(installer: installer)

        async let first: Void = manager.install(.turbo)
        async let second: Void = manager.install(.turbo)
        _ = await (first, second)

        XCTAssertEqual(installer.downloads, 1)
        XCTAssertEqual(manager.state(of: .turbo), .ready)

        installer.lateProgress?(0.2)
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(manager.state(of: .turbo), .ready)
    }

    func testRecoveredWordTimesAreShiftedAndPlaceholdersSurviveCleanupWithNoLanguage() async throws {
        struct ShiftedFakeSpans: SpanTranscribing {
            func transcribe(start: Double, end: Double) async throws -> [TranscriptSegment] {
                [TranscriptSegment(
                    timestamp: start + 2.0,
                    duration: 5.0,
                    text: "Recovered words.",
                    words: [
                        TranscriptWord(text: " Recovered", start: start + 2.0, end: start + 3.5, probability: 1),
                        TranscriptWord(text: " words.", start: start + 3.5, end: start + 7.0, probability: 1)
                    ]
                )]
            }
        }

        let levels = (0..<240).map { Double($0) * 0.5 < 100 ? Float(-20) : Float(-50) }
        let activity = AudioActivityAnalyzer.activity(levels: levels, frameDuration: 0.5)
        let guarded = await CoverageGuard.fill(
            segments: [
                TranscriptSegment(timestamp: 0, duration: 30, text: "First part."),
                TranscriptSegment(timestamp: 62, duration: 38, text: "Last part.")
            ],
            activity: activity,
            using: ShiftedFakeSpans()
        )
        let recovered = try XCTUnwrap(guarded.segments.first { $0.text == "Recovered words." })
        XCTAssertEqual(try XCTUnwrap(recovered.words?.first?.start), 30.0, accuracy: 0.6)

        let gap = TranscriptSegment(timestamp: 10, duration: 12, text: "", isGap: true)
        let cleaned = TranscriptPostProcessor.process([gap])
        XCTAssertEqual(cleaned.count, 1)
        XCTAssertEqual(cleaned.first?.isGap, true)
        let annotated = LanguageAnalyzer.annotate(cleaned)
        XCTAssertNil(annotated.first?.languageCode)
        XCTAssertTrue(LanguageAnalyzer.shares(annotated).isEmpty)
    }

    func testAllEnginesFailedListsEveryEngineAndSavedAppleFallsBackWhenUnavailable() async {
        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        do {
            _ = try await EngineRunner.run(steps: [.apple(locale: "en-US"), .whisper(.base)]) { _ in
                throw Boom()
            }
            XCTFail("Expected allEnginesFailed")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Apple Speech (en-US)"))
            XCTAssertTrue(error.localizedDescription.contains("Whisper Base"))
        }

        let steps = EngineSelector.steps(
            preferred: .apple,
            language: .english,
            installedModels: [.turbo],
            preferredModel: .turbo,
            appleSpeechAvailable: false,
            userLocale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(steps, [.whisper(.turbo)])
    }

    func testDuplicateActionItemsAreMergedAndOutsideMarkersAppearOnce() async {
        final class DuplicateModel: NotesModel, @unchecked Sendable {
            let maxChunkCharacters = 120
            func summarize(chunk: String, languageCode: String) async throws -> ChunkNotes {
                ChunkNotes(
                    summary: ["Summary"],
                    decisions: [],
                    actionItems: [NotesActionItem(task: "Send the report!", owner: nil, timestamp: nil)],
                    openQuestions: [],
                    topics: []
                )
            }
            func condense(_ bullets: [String], to maximum: Int, languageCode: String) async throws -> [String] {
                Array(bullets.prefix(maximum))
            }
        }

        let segments = [
            TranscriptSegment(timestamp: 10, duration: 10, text: "First long segment discussing the quarterly report."),
            TranscriptSegment(timestamp: 50, duration: 10, text: "Second long segment discussing the quarterly report.")
        ]
        let markers = [
            MarkerItem(timestamp: 2.0, label: "BeforeStart"),
            MarkerItem(timestamp: 120.0, label: "AfterEnd")
        ]

        let chunks = NotesChunker.chunks(segments, markers: markers, maxCharacters: 120)
        XCTAssertEqual(chunks.filter { $0.text.contains("BeforeStart") }.count, 1)
        XCTAssertEqual(chunks.filter { $0.text.contains("AfterEnd") }.count, 1)

        let outcome = await MeetingNotesGenerator(model: DuplicateModel()).generate(
            segments: segments,
            markers: markers,
            languageCode: "en"
        )
        guard case .notes(let notes) = outcome else {
            return XCTFail("Expected notes")
        }
        XCTAssertEqual(notes.actionItems.count, 1)
    }

    func testRecoveredGapsCarriedInTranscriptionResult() {
        let defaultResult = TranscriptionResult(fullText: "Hi", segments: [])
        XCTAssertNil(defaultResult.recoveredGaps)
        let withRecovered = TranscriptionResult(fullText: "Hi", segments: [], recoveredGaps: 3)
        XCTAssertEqual(withRecovered.recoveredGaps, 3)
    }
}
