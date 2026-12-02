import Foundation

public enum TranscriptPostProcessor {
    private static let annotationTags: Set<String> = [
        "inaudible", "laughter", "laughing", "laughs", "laughtering",
        "music", "music playing", "applause", "silence", "blank audio",
        "typing", "ambient", "ambient noise", "pause", "whistling",
        "coughing", "coughs", "sighs", "clears throat", "noise",
        "background noise", "foreign language",
        "speaking in foreign language", "speaking in a foreign language",
        "speaks foreign language", "speaks in foreign language"
    ]

    private static let exactHallucinations: Set<String> = [
        "thank you for watching",
        "thanks for watching",
        "thank you so much for watching",
        "like and subscribe",
        "vielen dank fürs zuschauen",
        "amara org"
    ]

    private static let prefixHallucinations: [String] = [
        "please subscribe",
        "subtitles by",
        "captions by",
        "untertitel im auftrag",
        "untertitelung im auftrag",
        "untertitelung des zdf",
        "untertitel der amara org",
        "untertitel von",
        "sous titrage",
        "sous titres"
    ]

    public static func cleanText(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "<\\|.*?\\|>", with: "", options: .regularExpression)
        s = stripAnnotations(s)
        s = s.replacingOccurrences(of: "♪", with: "")
        s = s.replacingOccurrences(of: ">>", with: "")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        if s.hasPrefix("- ") {
            s = String(s.dropFirst(2))
        } else if s.hasPrefix("– ") {
            s = String(s.dropFirst(2))
        }

        s = collapseLoops(s)
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")

        if !s.contains(where: \.isUppercase), let first = s.first, first.isLowercase {
            s = String(first).uppercased() + s.dropFirst()
        }

        guard s.contains(where: { $0.isLetter || $0.isNumber }) else {
            return ""
        }
        return s
    }

    public static func process(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        var kept: [TranscriptSegment] = []
        var prevNorm = ""
        var consecutiveCount = 0

        for seg in segments {
            if seg.isGap == true {
                kept.append(seg)
                continue
            }
            let cleaned = cleanText(seg.text)
            guard !cleaned.isEmpty else { continue }

            let norm = normalizeForComparison(cleaned)
            guard !norm.isEmpty, !isHallucination(norm) else { continue }

            if norm == prevNorm {
                let wordCount = norm.split(separator: " ").count
                if wordCount >= 3 || consecutiveCount >= 2 {
                    continue
                }
                consecutiveCount += 1
            } else {
                prevNorm = norm
                consecutiveCount = 1
            }

            let changed = cleaned != seg.text
            kept.append(TranscriptSegment(
                id: seg.id,
                timestamp: seg.timestamp,
                duration: seg.duration,
                text: cleaned,
                confidence: seg.confidence,
                languageCode: seg.languageCode,
                words: changed ? nil : seg.words,
                isGap: seg.isGap
            ))
        }

        return kept
    }

    private static func stripAnnotations(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "\\[([^\\[\\]]+)\\]|\\(([^()]+)\\)") else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result = text
        for match in matches.reversed() {
            let innerRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            let inner = ns.substring(with: innerRange)
            let normalized = inner
                .replacingOccurrences(of: "_", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
                .lowercased()
            if annotationTags.contains(normalized) {
                let swiftRange = Range(match.range, in: result)!
                result.replaceSubrange(swiftRange, with: "")
            }
        }
        return result
    }

    private static func collapseLoops(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 4 else { return text }

        let keys = words.map { normalizeWord($0) }
        var out: [String] = []
        var i = 0

        while i < words.count {
            var matched = false
            for n in 1...4 {
                let minRepeats = (n == 1) ? 4 : 3
                guard i + n * minRepeats <= words.count else { continue }
                let pattern = Array(keys[i..<(i + n)])
                guard pattern.allSatisfy({ !$0.isEmpty }) else { continue }
                var repeats = 1
                while i + (repeats + 1) * n <= words.count {
                    let nextSlice = Array(keys[(i + repeats * n)..<(i + (repeats + 1) * n)])
                    if nextSlice == pattern {
                        repeats += 1
                    } else {
                        break
                    }
                }
                if repeats >= minRepeats {
                    out.append(contentsOf: words[i..<(i + n)])
                    i += repeats * n
                    matched = true
                    break
                }
            }
            if !matched {
                out.append(words[i])
                i += 1
            }
        }

        return out.joined(separator: " ")
    }

    private static func normalizeWord(_ word: String) -> String {
        String(word.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func normalizeForComparison(_ text: String) -> String {
        var result = ""
        var inSpace = true
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                inSpace = false
            } else if !inSpace {
                result.append(" ")
                inSpace = true
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func isHallucination(_ normalized: String) -> Bool {
        if exactHallucinations.contains(normalized) {
            return true
        }
        return prefixHallucinations.contains { prefix in
            normalized == prefix || normalized.hasPrefix(prefix + " ")
        }
    }
}
