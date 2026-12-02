import Foundation
import NaturalLanguage

public struct LanguageShare: Equatable, Sendable {
    public let code: String
    public let fraction: Double

    public init(code: String, fraction: Double) {
        self.code = code
        self.fraction = fraction
    }
}

public enum LanguageAnalyzer {
    public static func annotate(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        var detected: [String?] = segments.map { seg in
            seg.isGap == true ? nil : detectLanguage(for: seg.text)
        }

        var lastKnown: String?
        for i in detected.indices {
            guard segments[i].isGap != true else { continue }
            if let lang = detected[i] {
                lastKnown = lang
            } else if let prev = lastKnown {
                detected[i] = prev
            }
        }

        if let firstKnown = detected.compactMap({ $0 }).first {
            for i in detected.indices where segments[i].isGap != true && detected[i] == nil {
                detected[i] = firstKnown
            }
        }

        return segments.enumerated().map { idx, seg in
            var copy = seg
            copy.languageCode = seg.isGap == true ? nil : detected[idx]
            return copy
        }
    }

    public static func shares(_ segments: [TranscriptSegment]) -> [LanguageShare] {
        var totals: [String: TimeInterval] = [:]
        var sum: TimeInterval = 0

        for seg in segments {
            guard seg.isGap != true, let code = seg.languageCode, !code.isEmpty else { continue }
            let dur = max(0, seg.duration)
            guard dur > 0 else { continue }
            totals[code, default: 0] += dur
            sum += dur
        }

        guard sum > 0 else { return [] }

        return totals
            .map { LanguageShare(code: $0.key, fraction: $0.value / sum) }
            .sorted {
                if $0.fraction != $1.fraction {
                    return $0.fraction > $1.fraction
                }
                return $0.code < $1.code
            }
    }

    public static func label(_ shares: [LanguageShare]) -> String {
        guard let top = shares.first else { return "Unknown" }
        if top.fraction >= 0.9 {
            return displayName(for: top.code)
        }
        let parts = shares
            .filter { $0.fraction >= 0.05 }
            .map { "\(displayName(for: $0.code)) \(Int(($0.fraction * 100.0).rounded()))%" }
        return parts.isEmpty ? displayName(for: top.code) : parts.joined(separator: " · ")
    }

    private static func detectLanguage(for text: String) -> String? {
        var totalLetters = 0
        var arabicLetters = 0
        for scalar in text.unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                totalLetters += 1
                if isArabicScript(scalar) {
                    arabicLetters += 1
                }
            }
        }
        if totalLetters > 0 && arabicLetters * 2 > totalLetters {
            return "fa"
        }

        let wordCount = text.split(whereSeparator: \.isWhitespace).count
        guard wordCount >= 3 else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .german]
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return nil }

        switch dominant {
        case .english: return "en"
        case .german: return "de"
        default: return nil
        }
    }

    private static func isArabicScript(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x0600...0x06FF).contains(v)
            || (0x0750...0x077F).contains(v)
            || (0xFB50...0xFDFF).contains(v)
            || (0xFE70...0xFEFF).contains(v)
    }

    private static func displayName(for code: String) -> String {
        switch code {
        case "en": return "English"
        case "de": return "German"
        case "fa": return "Farsi"
        default: return code.uppercased()
        }
    }
}
