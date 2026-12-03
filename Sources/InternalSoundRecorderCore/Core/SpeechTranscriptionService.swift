import Foundation
import AVFoundation
@preconcurrency import WhisperKit

public enum TranscriptionError: LocalizedError {
    case recognizerUnavailable(String)
    case onDeviceRecognitionUnavailable(String)
    case notAuthorized
    case noTranscriptionResult
    case fileNotFound(URL)
    case unsupportedLanguage(String)
    case allEnginesFailed([String])

    public var errorDescription: String? {
        switch self {
        case .recognizerUnavailable(let loc):
            return "Apple Speech Recognizer is not available for locale '\(loc)'."
        case .onDeviceRecognitionUnavailable(let loc):
            return "On-device Apple Speech recognition is not available for locale '\(loc)'."
        case .notAuthorized:
            return "Speech Recognition permission not granted in macOS Privacy & Security."
        case .noTranscriptionResult:
            return "No transcription text was recognized in the audio file."
        case .fileNotFound(let url):
            return "Audio file not found at: \(url.path)"
        case .unsupportedLanguage(let lang):
            return "Language '\(lang)' is not natively supported by Apple Speech Engine."
        case .allEnginesFailed(let reasons):
            return "All transcription engines failed: \(reasons.joined(separator: "; "))"
        }
    }
}

public final class SpeechTranscriptionService: @unchecked Sendable {

    public init() {}

    // MARK: - WhisperKit Engine

    private struct WhisperSpanTranscriber: SpanTranscribing, @unchecked Sendable {
        let audioURL: URL
        let pipe: WhisperKit
        let decodeOptions: DecodingOptions

        func transcribe(start: Double, end: Double) async throws -> [TranscriptSegment] {
            let samples = try AudioProcessor.loadAudioAsFloatArray(
                fromPath: audioURL.path,
                startTime: start,
                endTime: end
            )
            let results = try await pipe.transcribe(audioArray: samples, decodeOptions: decodeOptions)
            let mapped = WhisperDecoding.mapSegments(results.flatMap(\.segments))
            return mapped.map { seg in
                let shiftedWords = seg.words?.map { w in
                    TranscriptWord(
                        text: w.text,
                        start: w.start + start,
                        end: w.end + start,
                        probability: w.probability
                    )
                }
                return TranscriptSegment(
                    id: seg.id,
                    timestamp: seg.timestamp + start,
                    duration: seg.duration,
                    text: seg.text,
                    confidence: seg.confidence,
                    languageCode: seg.languageCode,
                    words: shiftedWords,
                    isGap: seg.isGap
                )
            }
        }
    }

    public func transcribeWithWhisper(
        audioURL: URL,
        model: WhisperModel? = nil,
        targetLanguage: String? = nil,
        installer: WhisperKitModelInstaller = .shared
    ) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.fileNotFound(audioURL)
        }

        let resolvedModel = model ?? .base
        let folder: URL
        if let installed = installer.installedFolder(for: resolvedModel) {
            folder = installed
        } else {
            folder = try await installer.download(resolvedModel) { _ in }
        }

        let pipe = try await installer.pipeline(for: resolvedModel, folder: folder)
        let decodeOptions = WhisperDecoding.makeOptions(language: targetLanguage)

        async let activityTask: AudioActivity? = try? AudioActivityAnalyzer.analyze(url: audioURL)
        let results = try await pipe.transcribe(audioPath: audioURL.path, decodeOptions: decodeOptions)
        let activity = await activityTask

        let mapped = WhisperDecoding.mapSegments(results.flatMap(\.segments))
        let cleaned = TranscriptPostProcessor.process(mapped)

        let finalSegments: [TranscriptSegment]
        let coverage: Double?
        let recoveredGaps: Int?
        if let activity {
            let spanTranscriber = WhisperSpanTranscriber(audioURL: audioURL, pipe: pipe, decodeOptions: decodeOptions)
            let guarded = await CoverageGuard.fill(segments: cleaned, activity: activity, using: spanTranscriber)
            finalSegments = guarded.segments
            coverage = guarded.report.coverage
            recoveredGaps = guarded.recoveredGaps
        } else {
            finalSegments = cleaned
            coverage = nil
            recoveredGaps = nil
        }

        let annotated = LanguageAnalyzer.annotate(finalSegments)
        let shares = LanguageAnalyzer.shares(annotated)
        let fullText = annotated.filter { $0.isGap != true }.map(\.text).joined(separator: " ")

        return TranscriptionResult(
            fullText: fullText,
            segments: annotated,
            detectedLanguages: shares.map(\.code),
            engineDescription: resolvedModel.engineName,
            coverage: coverage,
            recoveredGaps: recoveredGaps
        )
    }

    // MARK: - Core Transcription Engine

    public func transcribe(
        audioURL: URL,
        engine: TranscriptionEngine = .whisper,
        language: TranscriptionLanguage = .auto,
        whisperModel: WhisperModel? = nil,
        installer: WhisperKitModelInstaller = .shared
    ) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.fileNotFound(audioURL)
        }

        let installed = WhisperModel.allCases.filter { installer.installedFolder(for: $0) != nil }
        let steps = EngineSelector.steps(
            preferred: engine,
            language: language,
            installedModels: installed,
            preferredModel: whisperModel ?? .base,
            appleSpeechAvailable: AppleSpeechEngine.isAvailable,
            userLocale: .current
        )

        var stepCoverage: Double?
        let runResult = try await EngineRunner.run(steps: steps) { step in
            switch step {
            case .whisper(let model):
                let res = try await transcribeWithWhisper(
                    audioURL: audioURL,
                    model: model,
                    targetLanguage: language.whisperCode,
                    installer: installer
                )
                stepCoverage = res.coverage
                return res.segments
            case .apple(let locale):
                if #available(macOS 26.0, *) {
                    let res = try await AppleSpeechEngine.transcribe(audioURL: audioURL, localeIdentifier: locale)
                    stepCoverage = res.coverage
                    return res.segments
                } else {
                    throw TranscriptionError.recognizerUnavailable(locale)
                }
            }
        }

        let shares = LanguageAnalyzer.shares(runResult.segments)
        let fullText = runResult.segments.filter { $0.isGap != true }.map(\.text).joined(separator: " ")

        return TranscriptionResult(
            fullText: fullText,
            segments: runResult.segments,
            detectedLanguages: shares.map(\.code),
            engineDescription: runResult.engineDescription,
            coverage: stepCoverage
        )
    }

    // MARK: - Companion Artifact Export

    /// Saves companion files (.srt, _Notes.md, _Transcript.txt) alongside the audio recording.
    /// Standardized for auto-loading in media players (VLC, QuickTime, IINA).
    @discardableResult
    public func exportCompanionArtifacts(
        for audioURL: URL,
        result: TranscriptionResult,
        markers: [MarkerItem] = [],
        audioDuration: TimeInterval? = nil,
        recordedAt: Date? = nil
    ) throws -> (srtURL: URL?, notesURL: URL, transcriptURL: URL?) {
        let parentDir = audioURL.deletingLastPathComponent()
        let baseFilename = audioURL.deletingPathExtension().lastPathComponent

        // 1. Subtitle File: [BaseName].srt (exact same basename for auto-loading in players)
        var finalSrtURL: URL? = nil
        let srtURL = parentDir.appendingPathComponent("\(baseFilename).srt")
        if !result.segments.isEmpty || !result.fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let srtContent = result.srtFormat
            if !srtContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try srtContent.write(to: srtURL, atomically: true, encoding: .utf8)
                finalSrtURL = srtURL
            }
        }

        // 2. Plain Text Transcript: [BaseName]_Transcript.txt
        var finalTxtURL: URL? = nil
        let txtURL = parentDir.appendingPathComponent("\(baseFilename)_Transcript.txt")
        let plainTranscript = result.segments.isEmpty ? result.fullText : TranscriptFormatter.plainText(result.segments)
        if !plainTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try plainTranscript.write(to: txtURL, atomically: true, encoding: .utf8)
            finalTxtURL = txtURL
        }

        // 3. Structured Markdown Meeting Notes: [BaseName]_Notes.md
        // ALWAYS generated even if speech recognition is empty, ensuring markers & metadata are preserved!
        let notesURL = parentDir.appendingPathComponent("\(baseFilename)_Notes.md")
        let shares = LanguageAnalyzer.shares(result.segments)
        let langName = shares.isEmpty
            ? result.detectedLanguages.first.flatMap { Locale.current.localizedString(forIdentifier: $0) }
            : LanguageAnalyzer.label(shares)
        let notesContent = result.markdownMeetingNotes(
            recordingName: audioURL.lastPathComponent,
            markers: markers,
            audioDuration: audioDuration,
            languageName: langName,
            recordedAt: recordedAt
        )
        try notesContent.write(to: notesURL, atomically: true, encoding: .utf8)

        return (finalSrtURL, notesURL, finalTxtURL)
    }
}
