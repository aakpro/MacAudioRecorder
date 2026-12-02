import Foundation

public enum SRTLinter {
    public enum Issue: Equatable, Sendable {
        case overlap(Int)
        case lineTooLong(Int)
        case tooManyLines(Int)
        case empty(Int)
        case tooShort(Int)
        case tooLong(Int)
        case fastReading(Int)
    }

    public static func lint(_ cards: [SubtitleCard]) -> [Issue] {
        var issues: [Issue] = []
        for (i, card) in cards.enumerated() {
            let number = i + 1
            if card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.empty(number))
            }
            if card.lines.count > 2 {
                issues.append(.tooManyLines(number))
            }
            if card.lines.contains(where: { $0.count > 42 && $0.split(whereSeparator: \.isWhitespace).count > 1 }) {
                issues.append(.lineTooLong(number))
            }
            let duration = card.end - card.start
            if duration < 0.299 {
                issues.append(.tooShort(number))
            } else if duration > 7.001 {
                issues.append(.tooLong(number))
            }
            if duration > 0 && Double(card.text.count) / duration > 20.0 {
                issues.append(.fastReading(number))
            }
            if i + 1 < cards.count && card.end > cards[i + 1].start {
                issues.append(.overlap(number))
            }
        }
        return issues
    }

    public static func parse(_ srt: String) -> [SubtitleCard] {
        let normalized = srt.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cards: [SubtitleCard] = []

        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timeIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timeIdx].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = parseTimestamp(parts[0].trimmingCharacters(in: .whitespaces)),
                  let end = parseTimestamp(parts[1].trimmingCharacters(in: .whitespaces)) else {
                continue
            }
            let textLines = Array(lines[(timeIdx + 1)...]).filter { !$0.isEmpty }
            cards.append(SubtitleCard(start: start, end: end, lines: textLines))
        }

        return cards
    }

    private static func parseTimestamp(_ text: String) -> TimeInterval? {
        let clean = text.replacingOccurrences(of: ",", with: ".")
        let hms = clean.split(separator: ":")
        guard hms.count == 3,
              let h = Double(hms[0]),
              let m = Double(hms[1]),
              let s = Double(hms[2]) else {
            return nil
        }
        return h * 3600 + m * 60 + s
    }
}
