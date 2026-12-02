import Foundation

public struct NotesChunk: Equatable, Sendable {
    public let text: String
    public let range: ClosedRange<TimeInterval>

    public init(text: String, range: ClosedRange<TimeInterval>) {
        self.text = text
        self.range = range
    }
}

public enum NotesChunker {
    private struct Line {
        let time: TimeInterval
        let endTime: TimeInterval
        let text: String
    }

    public static func chunks(
        _ segments: [TranscriptSegment],
        markers: [MarkerItem],
        maxCharacters: Int
    ) -> [NotesChunk] {
        let limit = max(40, maxCharacters)
        var lines: [Line] = []

        for seg in segments {
            guard seg.isGap != true else { continue }
            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let formatted = "[\(formatTimestamp(seg.timestamp))] \(trimmed)"
            if formatted.count <= limit {
                lines.append(Line(time: seg.timestamp, endTime: seg.endTimestamp, text: formatted))
            } else {
                lines.append(contentsOf: splitLongSegment(seg, text: trimmed, limit: limit))
            }
        }

        guard !lines.isEmpty else { return [] }

        var grouped: [[Line]] = []
        var current: [Line] = []

        for line in lines {
            if current.isEmpty {
                current = [line]
            } else {
                let currentLen = current.reduce(0) { $0 + $1.text.count } + (current.count - 1)
                if currentLen + 1 + line.text.count <= limit {
                    current.append(line)
                } else {
                    let prevLast = current.last!
                    grouped.append(current)
                    if prevLast.text.count + 1 + line.text.count <= limit {
                        current = [prevLast, line]
                    } else {
                        current = [line]
                    }
                }
            }
        }
        if !current.isEmpty {
            grouped.append(current)
        }

        // Assign each marker once to the first containing chunk, else nearest chunk.
        var markerAssignments: [[Line]] = Array(repeating: [], count: grouped.count)
        let ranges = grouped.map { ($0.first!.time)...($0.last!.endTime) }

        for marker in markers {
            let markerText = "[\(formatTimestamp(marker.timestamp))] MARKER: \(marker.label)"
            let targetIndex: Int
            if let containing = ranges.firstIndex(where: { $0.contains(marker.timestamp) }) {
                targetIndex = containing
            } else {
                targetIndex = ranges.enumerated().min(by: { a, b in
                    distance(from: marker.timestamp, to: a.element) < distance(from: marker.timestamp, to: b.element)
                })?.offset ?? 0
            }
            markerAssignments[targetIndex].append(Line(time: marker.timestamp, endTime: marker.timestamp, text: markerText))
        }

        var result: [NotesChunk] = []
        for i in grouped.indices {
            var chunkLines = grouped[i]
            for mLine in markerAssignments[i] {
                let currentLen = chunkLines.reduce(0) { $0 + $1.text.count } + max(0, chunkLines.count - 1)
                if currentLen + 1 + mLine.text.count <= limit {
                    chunkLines.append(mLine)
                } else if chunkLines.count > 1 {
                    chunkLines.removeFirst()
                    chunkLines.append(mLine)
                }
            }
            let text = chunkLines.map(\.text).joined(separator: "\n")
            let minTime = chunkLines.map(\.time).min() ?? 0
            let maxTime = chunkLines.map(\.endTime).max() ?? minTime
            result.append(NotesChunk(text: text, range: minTime...max(minTime, maxTime)))
        }

        return result
    }

    private static func splitLongSegment(_ seg: TranscriptSegment, text: String, limit: Int) -> [Line] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }

        var parts: [String] = []
        var current = ""
        let prefixReserve = "[\(formatTimestamp(seg.endTimestamp))] ".count
        let maxBody = max(10, limit - prefixReserve)

        for word in words {
            if current.isEmpty {
                if word.count <= maxBody {
                    current = word
                } else {
                    var idx = word.startIndex
                    while idx < word.endIndex {
                        let end = word.index(idx, offsetBy: maxBody, limitedBy: word.endIndex) ?? word.endIndex
                        parts.append(String(word[idx..<end]))
                        idx = end
                    }
                }
            } else if current.count + 1 + word.count <= maxBody {
                current += " " + word
            } else {
                parts.append(current)
                current = word
            }
        }
        if !current.isEmpty {
            parts.append(current)
        }

        let totalChars = max(1, parts.reduce(0) { $0 + $1.count })
        var cursor = seg.timestamp
        var out: [Line] = []
        for (idx, part) in parts.enumerated() {
            let frac = Double(part.count) / Double(totalChars)
            let end = (idx == parts.count - 1) ? seg.endTimestamp : cursor + seg.duration * frac
            out.append(Line(time: cursor, endTime: end, text: "[\(formatTimestamp(cursor))] \(part)"))
            cursor = end
        }
        return out
    }

    private static func distance(from time: TimeInterval, to range: ClosedRange<TimeInterval>) -> TimeInterval {
        if range.contains(time) { return 0 }
        if time < range.lowerBound { return range.lowerBound - time }
        return time - range.upperBound
    }

    static func formatTimestamp(_ time: TimeInterval) -> String {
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
