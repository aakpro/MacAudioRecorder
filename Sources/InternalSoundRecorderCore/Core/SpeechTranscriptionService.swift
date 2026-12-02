import Foundation
@preconcurrency import Speech
import AVFoundation
@preconcurrency import WhisperKit

private final class RecognitionContext: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false
    private var task: SFSpeechRecognitionTask?
    private var latestResult: SFSpeechRecognitionResult?

    func setTask(_ t: SFSpeechRecognitionTask) {
        lock.lock()
        defer { lock.unlock() }
        self.task = t
    }

    func setLatestResult(_ r: SFSpeechRecognitionResult) {
        lock.lock()
        defer { lock.unlock() }
        self.latestResult = r
    }

    func resumeOnce(action: (SFSpeechRecognitionTask?, SFSpeechRecognitionResult?) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !hasResumed else { return }
        hasResumed = true
        action(task, latestResult)
    }
}

public enum TranscriptionError: LocalizedError {
    case recognizerUnavailable(String)
    case onDeviceRecognitionUnavailable(String)
    case notAuthorized
    case noTranscriptionResult
    case fileNotFound(URL)
    case unsupportedLanguage(String)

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
        }
    }
}

public final class SpeechTranscriptionService: @unchecked Sendable {

    public init() {}

    // MARK: - Supported Locales Discovery

    /// Resolves the best available locale identifier given a preferred ID or "auto"
    public static func resolveLocaleIdentifier(_ preferred: String) -> String {
        let supported = SFSpeechRecognizer.supportedLocales().map { $0.identifier }

        if preferred != "auto" && supported.contains(preferred) {
            return preferred
        }

        // Try exact match with current system locale
        let sysLocaleID = Locale.current.identifier.replacingOccurrences(of: "_", with: "-")
        if supported.contains(sysLocaleID) {
            return sysLocaleID
        }

        // Try matching language prefix (e.g. "en" -> "en-US", "de" -> "de-DE")
        let langPrefix = Locale.current.language.languageCode?.identifier ?? "en"
        if let match = supported.first(where: { $0.hasPrefix("\(langPrefix)-") }) {
            return match
        }

        // Default fallback
        return "en-US"
    }

    // MARK: - Permissions

    public static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    public static var isAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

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
        if let activity {
            let spanTranscriber = WhisperSpanTranscriber(audioURL: audioURL, pipe: pipe, decodeOptions: decodeOptions)
            let guarded = await CoverageGuard.fill(segments: cleaned, activity: activity, using: spanTranscriber)
            finalSegments = guarded.segments
            coverage = guarded.report.coverage
        } else {
            finalSegments = cleaned
            coverage = nil
        }

        let annotated = LanguageAnalyzer.annotate(finalSegments)
        let shares = LanguageAnalyzer.shares(annotated)
        let fullText = annotated.filter { $0.isGap != true }.map(\.text).joined(separator: " ")

        return TranscriptionResult(
            fullText: fullText,
            segments: annotated,
            detectedLanguages: shares.map(\.code),
            engineDescription: resolvedModel.engineName,
            coverage: coverage
        )
    }

    // MARK: - Core Transcription Engine

    public func transcribe(
        audioURL: URL,
        engine: TranscriptionEngine = .whisper,
        language: TranscriptionLanguage = .auto,
        whisperModel: WhisperModel? = nil
    ) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.fileNotFound(audioURL)
        }

        if engine == .whisper {
            do {
                return try await transcribeWithWhisper(
                    audioURL: audioURL,
                    model: whisperModel,
                    targetLanguage: language.whisperCode
                )
            } catch {
                // If WhisperKit encounters an issue, fallback to Apple Speech
                return try await transcribeWithAppleSpeech(
                    audioURL: audioURL,
                    language: language
                )
            }
        } else {
            return try await transcribeWithAppleSpeech(
                audioURL: audioURL,
                language: language
            )
        }
    }

    public func transcribeWithAppleSpeech(
        audioURL: URL,
        language: TranscriptionLanguage = .auto
    ) async throws -> TranscriptionResult {
        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            throw TranscriptionError.fileNotFound(audioURL)
        }

        let resolvedPrimary: String
        switch language {
        case .english:
            resolvedPrimary = "en-US"
        case .german:
            resolvedPrimary = "de-DE"
        case .auto:
            resolvedPrimary = Self.resolveLocaleIdentifier("auto")
        case .farsi:
            throw TranscriptionError.unsupportedLanguage("Farsi")
        }

        // Check or request speech recognition permission
        let authStatus = SFSpeechRecognizer.authorizationStatus()
        if authStatus != .authorized {
            let granted = await Self.requestAuthorization()
            guard granted else { throw TranscriptionError.notAuthorized }
        }

        guard let primaryRecognizer = SFSpeechRecognizer(locale: Locale(identifier: resolvedPrimary)),
              primaryRecognizer.isAvailable else {
            throw TranscriptionError.recognizerUnavailable(resolvedPrimary)
        }

        // Execute primary recognition pass
        do {
            return try await executeRecognitionTask(
                audioURL: audioURL,
                recognizer: primaryRecognizer
            )
        } catch {
            // Handle silence or no speech detected (kAFAssistantErrorDomain Code=1110)
            let nsError = error as NSError
            if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110 {
                return TranscriptionResult(fullText: "", segments: [], detectedLanguages: [resolvedPrimary])
            }
            throw error
        }
    }

    private func executeRecognitionTask(
        audioURL: URL,
        recognizer: SFSpeechRecognizer
    ) async throws -> TranscriptionResult {
        guard recognizer.supportsOnDeviceRecognition else {
            throw TranscriptionError.onDeviceRecognitionUnavailable(recognizer.locale.identifier)
        }
        return try await performSingleRecognition(
            audioURL: audioURL,
            recognizer: recognizer
        )
    }

    private func performSingleRecognition(
        audioURL: URL,
        recognizer: SFSpeechRecognizer
    ) async throws -> TranscriptionResult {
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.requiresOnDeviceRecognition = true

        return try await withCheckedThrowingContinuation { continuation in
            let context = RecognitionContext()
            let localeID = recognizer.locale.identifier

            let task = recognizer.recognitionTask(with: request) { result, error in
                if let r = result {
                    context.setLatestResult(r)
                }

                if let error = error {
                    context.resumeOnce { _, savedResult in
                        // If we already captured valid speech transcription segments before the error/EOF,
                        // return what was captured rather than discarding the transcript!
                        if let best = savedResult?.bestTranscription, !best.segments.isEmpty {
                            let segments = best.segments.map { s in
                                TranscriptSegment(
                                    timestamp: s.timestamp,
                                    duration: s.duration,
                                    text: s.substring,
                                    confidence: s.confidence,
                                    languageCode: localeID
                                )
                            }
                            let res = TranscriptionResult(
                                fullText: best.formattedString,
                                segments: segments,
                                detectedLanguages: [localeID]
                            )
                            continuation.resume(returning: res)
                            return
                        }

                        let nsErr = error as NSError
                        // Silence or no speech detected (kAFAssistantErrorDomain Code=1110)
                        if nsErr.domain == "kAFAssistantErrorDomain" && nsErr.code == 1110 {
                            continuation.resume(returning: TranscriptionResult(fullText: "", segments: [], detectedLanguages: [localeID]))
                        } else {
                            continuation.resume(throwing: error)
                        }
                    }
                    return
                }

                guard let finalResult = result, finalResult.isFinal else { return }

                context.resumeOnce { _, _ in
                    let best = finalResult.bestTranscription
                    let segments = best.segments.map { s in
                        TranscriptSegment(
                            timestamp: s.timestamp,
                            duration: s.duration,
                            text: s.substring,
                            confidence: s.confidence,
                            languageCode: localeID
                        )
                    }
                    let res = TranscriptionResult(
                        fullText: best.formattedString,
                        segments: segments,
                        detectedLanguages: [localeID]
                    )
                    continuation.resume(returning: res)
                }
            }

            context.setTask(task)

            // Safety timeout: If recognition takes longer than 90 seconds without callback, cancel safely
            DispatchQueue.global().asyncAfter(deadline: .now() + 90.0) {
                context.resumeOnce { currentTask, savedResult in
                    currentTask?.cancel()

                    if let best = savedResult?.bestTranscription, !best.segments.isEmpty {
                        let segments = best.segments.map { s in
                            TranscriptSegment(
                                timestamp: s.timestamp,
                                duration: s.duration,
                                text: s.substring,
                                confidence: s.confidence,
                                languageCode: localeID
                            )
                        }
                        continuation.resume(returning: TranscriptionResult(
                            fullText: best.formattedString,
                            segments: segments,
                            detectedLanguages: [localeID]
                        ))
                    } else {
                        continuation.resume(returning: TranscriptionResult(fullText: "", segments: [], detectedLanguages: [localeID]))
                    }
                }
            }
        }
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
