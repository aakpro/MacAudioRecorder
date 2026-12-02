import Foundation
@preconcurrency import WhisperKit

public enum WhisperDecoding {
    public static func makeOptions(language: String?) -> DecodingOptions {
        var o = DecodingOptions()
        if let language, !language.isEmpty, language != "auto" {
            o.language = language.components(separatedBy: "-").first ?? language
            o.detectLanguage = false
        } else {
            o.detectLanguage = true
        }
        o.skipSpecialTokens = true
        o.wordTimestamps = true
        o.temperatureFallbackCount = 5
        o.logProbThreshold = -1.0
        o.compressionRatioThreshold = 2.4
        o.firstTokenLogProbThreshold = nil   // The default of -1.5 drops whole 30 s windows.
        return o
    }

    public static func mapSegments(_ segments: [TranscriptionSegment]) -> [TranscriptSegment] {
        segments.compactMap { seg in
            let cleanedText = stripSpecialTokens(seg.text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanedText.isEmpty else { return nil }

            let mappedWords: [TranscriptWord]? = seg.words.flatMap { words in
                let cleaned = words.compactMap { w -> TranscriptWord? in
                    let wordText = stripSpecialTokens(w.word)
                    guard !wordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    return TranscriptWord(
                        text: wordText,
                        start: TimeInterval(w.start),
                        end: TimeInterval(w.end),
                        probability: w.probability
                    )
                }
                return cleaned.isEmpty ? nil : cleaned
            }

            return TranscriptSegment(
                timestamp: TimeInterval(seg.start),
                duration: max(0.1, TimeInterval(seg.end - seg.start)),
                text: cleanedText,
                confidence: confidence(fromAvgLogprob: seg.avgLogprob),
                languageCode: nil,
                words: mappedWords
            )
        }
    }

    public static func confidence(fromAvgLogprob value: Float) -> Float {
        min(1.0, max(0.0, exp(value)))
    }

    private static func stripSpecialTokens(_ text: String) -> String {
        text.replacingOccurrences(of: "<\\|.*?\\|>", with: "", options: .regularExpression)
    }
}
