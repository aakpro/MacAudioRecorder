import XCTest
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P09AcceptanceTests: XCTestCase {
    private let canada = Locale(identifier: "en_CA")
    private let austria = Locale(identifier: "de_AT")
    private let iran = Locale(identifier: "fa_IR")

    func testAppleLocaleIsNeverGuessed() {
        func locale(_ language: TranscriptionLanguage, _ user: Locale) -> String? {
            EngineSelector.appleLocaleIdentifier(language: language, userLocale: user)
        }
        XCTAssertEqual(locale(.english, canada), "en-CA")
        XCTAssertEqual(locale(.english, austria), "en-US")
        XCTAssertEqual(locale(.german, canada), "de-DE")
        XCTAssertEqual(locale(.german, austria), "de-AT")
        XCTAssertEqual(locale(.auto, canada), "en-CA")
        XCTAssertEqual(locale(.auto, austria), "de-AT")
        XCTAssertNil(locale(.auto, iran))
        XCTAssertNil(locale(.farsi, canada), "Apple has no Farsi speech recognition")
    }

    private func steps(
        _ preferred: TranscriptionEngine, _ language: TranscriptionLanguage = .auto, installed: [WhisperModel] = [.turbo, .base],
        model: WhisperModel = .turbo, apple: Bool = true, user: Locale = Locale(identifier: "en_CA")
    ) -> [EngineStep] {
        EngineSelector.steps(
            preferred: preferred, language: language, installedModels: installed, preferredModel: model,
            appleSpeechAvailable: apple, userLocale: user
        )
    }

    func testWhisperFirstThenApple() {
        XCTAssertEqual(steps(.whisper), [.whisper(.turbo), .apple(locale: "en-CA")])
        XCTAssertEqual(steps(.whisper, installed: [.base]), [.whisper(.base), .apple(locale: "en-CA")])
    }

    func testBeforeMacOS26ThereIsOnlyWhisper() {
        XCTAssertEqual(steps(.whisper, apple: false), [.whisper(.turbo)])
        XCTAssertEqual(steps(.apple, apple: false), [.whisper(.turbo)])
        XCTAssertEqual(steps(.whisper, installed: [], apple: false), [.whisper(.base)], "Base is downloaded on demand")
    }

    func testNoModelInstalledUsesAppleFirst() {
        XCTAssertEqual(steps(.whisper, installed: []), [.apple(locale: "en-CA"), .whisper(.base)])
    }

    func testAppleChosenByTheUser() {
        XCTAssertEqual(steps(.apple, .german), [.apple(locale: "de-DE"), .whisper(.turbo)])
    }

    func testFarsiAlwaysUsesWhisper() {
        XCTAssertEqual(steps(.apple, .farsi), [.whisper(.turbo)])
        XCTAssertEqual(steps(.whisper, .farsi, installed: []), [.whisper(.base)])
    }

    func testFallbacksAreVisible() {
        XCTAssertEqual(EngineSelector.description(of: .whisper(.turbo), failures: []), "Whisper Large v3 Turbo")
        XCTAssertEqual(
            EngineSelector.description(of: .apple(locale: "de-DE"), failures: ["Whisper Large v3 Turbo: out of memory"]),
            "Apple Speech (de-DE), because: Whisper Large v3 Turbo: out of memory"
        )
    }

    func testRunnerTriesTheStepsInOrder() async throws {
        struct Broken: LocalizedError { var errorDescription: String? { "out of memory" } }
        let result = try await EngineRunner.run(steps: [.whisper(.turbo), .apple(locale: "en-CA")]) { step in
            if case .whisper = step { throw Broken() }
            return [TranscriptSegment(timestamp: 0, duration: 1, text: "Hello")]
        }
        XCTAssertEqual(result.segments.map(\.text), ["Hello"])
        XCTAssertEqual(result.engineDescription, "Apple Speech (en-CA), because: Whisper Large v3 Turbo: out of memory")

        do {
            _ = try await EngineRunner.run(steps: [.whisper(.base)]) { _ in throw Broken() }
            XCTFail("When every engine fails the error must reach the user")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("out of memory"))
        }
    }
}
