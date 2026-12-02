import Foundation

public enum TranscriptFormatter {
    public static func plainText(_ segments: [TranscriptSegment]) -> String {
        guard !segments.isEmpty else { return "" }

        var paragraphs: [String] = []
        var currentTexts: [String] = []
        var paragraphStart: TimeInterval = 0
        var prevEnd: TimeInterval = 0
        var prevLang: String?
        var paragraphHeader = ""

        for (i, seg) in segments.enumerated() {
            if seg.isGap == true {
                if !currentTexts.isEmpty {
                    paragraphs.append("\(paragraphHeader)\(currentTexts.joined(separator: " "))")
                    currentTexts.removeAll(keepingCapacity: true)
                }
                paragraphs.append("⚠️ [\(formatGapTimestamp(seg.timestamp))–\(formatGapTimestamp(seg.endTimestamp)) — speech not transcribed]")
                prevEnd = seg.endTimestamp
                continue
            }

            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let langChanged: Bool
            if let lang = seg.languageCode, let prev = prevLang, !lang.isEmpty, lang != prev {
                langChanged = true
            } else {
                langChanged = false
            }

            let startNew = currentTexts.isEmpty
                || (seg.timestamp - prevEnd >= 2.0)
                || (seg.timestamp - paragraphStart >= 60.0)
                || langChanged

            if startNew {
                if !currentTexts.isEmpty {
                    paragraphs.append("\(paragraphHeader)\(currentTexts.joined(separator: " "))")
                    currentTexts.removeAll(keepingCapacity: true)
                }
                paragraphStart = seg.timestamp
                let timeTag = formatTimestamp(seg.timestamp)
                if langChanged, let lang = seg.languageCode {
                    paragraphHeader = "[\(timeTag)] (\(lang.uppercased())) "
                } else {
                    paragraphHeader = "[\(timeTag)] "
                }
            }

            currentTexts.append(trimmed)
            prevEnd = seg.endTimestamp
            if let lang = seg.languageCode, !lang.isEmpty {
                prevLang = lang
            }
            _ = i
        }

        if !currentTexts.isEmpty {
            paragraphs.append("\(paragraphHeader)\(currentTexts.joined(separator: " "))")
        }

        guard !paragraphs.isEmpty else { return "" }
        return paragraphs.joined(separator: "\n\n") + "\n"
    }

    private static func formatTimestamp(_ time: TimeInterval) -> String {
        let total = Int(max(0, time))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    private static func formatGapTimestamp(_ time: TimeInterval) -> String {
        let total = Int(max(0, time))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
