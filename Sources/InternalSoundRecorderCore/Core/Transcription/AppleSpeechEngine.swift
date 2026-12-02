import Foundation
import AVFoundation
import CoreMedia
#if canImport(Speech)
import Speech
#endif

public enum AppleSpeechEngine {
    public static var isAvailable: Bool {
        #if canImport(Speech)
        if #available(macOS 26.0, *) {
            return SpeechTranscriber.isAvailable
        }
        #endif
        return false
    }

    @available(macOS 26.0, *)
    public static func transcribe(
        audioURL: URL,
        localeIdentifier: String
    ) async throws -> (segments: [TranscriptSegment], coverage: Double?) {
        #if canImport(Speech)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier)) else {
            throw TranscriptionError.recognizerUnavailable(localeIdentifier)
        }

        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange]
        )

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let langCode = locale.language.languageCode?.identifier

        let collector = Task<[TranscriptSegment], Error> {
            var collected: [TranscriptSegment] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }

                let start = CMTimeGetSeconds(result.range.start)
                let duration = max(0.1, CMTimeGetSeconds(result.range.duration))

                var words: [TranscriptWord] = []
                for run in result.text.runs {
                    let piece = String(result.text[run.range].characters)
                    guard !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    if let timeRange = run.audioTimeRange {
                        let wStart = CMTimeGetSeconds(timeRange.start)
                        let wDur = max(0, CMTimeGetSeconds(timeRange.duration))
                        words.append(TranscriptWord(
                            text: piece,
                            start: wStart,
                            end: wStart + wDur,
                            probability: 1.0
                        ))
                    }
                }

                collected.append(TranscriptSegment(
                    timestamp: start,
                    duration: duration,
                    text: text,
                    confidence: nil,
                    languageCode: langCode,
                    words: words.isEmpty ? nil : words
                ))
            }
            return collected
        }

        let rawSegments: [TranscriptSegment]
        do {
            let file = try AVAudioFile(forReading: audioURL)
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            rawSegments = try await collector.value
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }

        let cleaned = TranscriptPostProcessor.process(rawSegments)
        let coverage: Double?
        if let activity = try? AudioActivityAnalyzer.analyze(url: audioURL) {
            coverage = TranscriptCoverage.report(activity: activity, segments: cleaned).coverage
        } else {
            coverage = nil
        }

        return (cleaned, coverage)
        #else
        throw TranscriptionError.recognizerUnavailable(localeIdentifier)
        #endif
    }
}
