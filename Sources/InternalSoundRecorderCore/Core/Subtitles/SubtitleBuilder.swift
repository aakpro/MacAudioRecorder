import Foundation

public struct SubtitleCard: Equatable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval
    public let lines: [String]

    public var text: String {
        lines.joined(separator: " ")
    }

    public init(start: TimeInterval, end: TimeInterval, lines: [String]) {
        self.start = start
        self.end = end
        self.lines = lines
    }
}

public enum SubtitleBuilder {
    private struct Token {
        var text: String
        var start: TimeInterval
        var end: TimeInterval
    }

    private static let sentenceEnders: Set<Character> = [".", "?", "!", "…", "؟"]
    private static let closingPunctuation: Set<Character> = ["\"", "'", "”", "’", ")", "]", "}"]

    public static func build(_ segments: [TranscriptSegment]) -> [SubtitleCard] {
        let tokens = extractTokens(from: segments)
        guard !tokens.isEmpty else { return [] }

        var groups: [[Token]] = []
        var current: [Token] = []

        for token in tokens {
            if let first = current.first, let last = current.last {
                let currentText = current.map(\.text).joined(separator: " ")
                let candidateText = currentText + " " + token.text
                let gapBreak = token.start - last.end >= 0.5
                let wrapBreak = wrap(candidateText) == nil
                let durationBreak = token.end - first.start > 7.0
                let sentenceBreak = currentText.count >= 15 && endsSentence(last.text)

                if gapBreak || wrapBreak || durationBreak || sentenceBreak {
                    groups.append(current)
                    current = [token]
                } else {
                    current.append(token)
                }
            } else {
                current = [token]
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }

        var cards: [SubtitleCard] = []
        cards.reserveCapacity(groups.count)
        var prevEnd: TimeInterval = 0

        for (i, group) in groups.enumerated() {
            guard let first = group.first, let last = group.last else { continue }
            let cardText = group.map(\.text).joined(separator: " ")
            let start = i == 0 ? first.start : max(first.start, prevEnd + 0.08)
            let wanted = min(
                max(last.end, start + 1.0, start + Double(cardText.count) / 20.0),
                start + 7.0
            )
            let end: TimeInterval
            if i + 1 < groups.count, let nextFirst = groups[i + 1].first {
                let limit = nextFirst.start - 0.08
                end = min(wanted, max(limit, start + 0.3))
            } else {
                end = wanted
            }
            prevEnd = end
            let lines = wrap(cardText) ?? [cardText]
            cards.append(SubtitleCard(start: start, end: end, lines: lines))
        }

        return cards
    }

    public static func wrap(_ text: String, maxLineLength: Int = 42) -> [String]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= maxLineLength {
            return [trimmed]
        }

        let words = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return nil }

        var bestLines: [String]?
        var bestDiff = Int.max

        for split in 1..<words.count {
            let line1 = words[0..<split].joined(separator: " ")
            let line2 = words[split..<words.count].joined(separator: " ")
            if line1.count <= maxLineLength && line2.count <= maxLineLength {
                let diff = abs(line1.count - line2.count)
                if diff < bestDiff {
                    bestDiff = diff
                    bestLines = [line1, line2]
                }
            }
        }

        return bestLines
    }

    public static func timestamp(_ time: TimeInterval) -> String {
        let totalMillis = Int((max(0, time) * 1000.0).rounded())
        let hours = totalMillis / 3_600_000
        let minutes = (totalMillis % 3_600_000) / 60_000
        let seconds = (totalMillis % 60_000) / 1_000
        let millis = totalMillis % 1_000
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, seconds, millis)
    }

    public static func srt(_ cards: [SubtitleCard]) -> String {
        guard !cards.isEmpty else { return "" }
        var out = ""
        for (index, card) in cards.enumerated() {
            out += "\(index + 1)\n"
            out += "\(timestamp(card.start)) --> \(timestamp(card.end))\n"
            out += "\(card.lines.joined(separator: "\n"))\n\n"
        }
        return out
    }

    private static func extractTokens(from segments: [TranscriptSegment]) -> [Token] {
        let sorted = segments.sorted { $0.timestamp < $1.timestamp }
        var raw: [Token] = []

        for seg in sorted {
            if let words = seg.words, !words.isEmpty {
                for (idx, w) in words.enumerated() {
                    let startsWithSpace = w.text.first?.isWhitespace ?? false
                    let piece = w.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !piece.isEmpty else { continue }
                    if idx == 0 || startsWithSpace || raw.isEmpty {
                        raw.append(Token(text: piece, start: w.start, end: w.end))
                    } else {
                        raw[raw.count - 1].text += piece
                        raw[raw.count - 1].end = max(raw[raw.count - 1].end, w.end)
                    }
                }
            } else {
                let parts = seg.text.split(whereSeparator: \.isWhitespace).map(String.init)
                guard !parts.isEmpty else { continue }
                let totalWeight = parts.reduce(0.0) { $0 + Double($1.count + 1) }
                let segStart = seg.timestamp
                let segDuration = max(0, seg.duration)
                var cursor = segStart
                for (idx, part) in parts.enumerated() {
                    let isLast = idx == parts.count - 1
                    let partEnd: TimeInterval
                    if isLast {
                        partEnd = seg.endTimestamp
                    } else {
                        let fraction = Double(part.count + 1) / totalWeight
                        partEnd = cursor + segDuration * fraction
                    }
                    raw.append(Token(text: part, start: cursor, end: partEnd))
                    cursor = partEnd
                }
            }
        }

        var prevStart: TimeInterval = 0
        return raw.map { token in
            let start = max(prevStart, token.start)
            let end = max(start, token.end)
            prevStart = start
            return Token(text: token.text, start: start, end: end)
        }
    }

    private static func endsSentence(_ text: String) -> Bool {
        for ch in text.reversed() {
            if closingPunctuation.contains(ch) { continue }
            return sentenceEnders.contains(ch)
        }
        return false
    }
}
