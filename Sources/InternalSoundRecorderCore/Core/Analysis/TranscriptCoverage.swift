import Foundation

public struct CoverageReport: Equatable, Sendable {
    public let coverage: Double
    public let gaps: [ClosedRange<Double>]

    public init(coverage: Double, gaps: [ClosedRange<Double>]) {
        self.coverage = coverage
        self.gaps = gaps
    }
}

public enum TranscriptCoverage {
    public static func report(activity: AudioActivity, segments: [TranscriptSegment]) -> CoverageReport {
        let intervals = coveredIntervals(from: segments)
        let frameCount = activity.active.count
        guard frameCount > 0 else {
            return CoverageReport(coverage: 1.0, gaps: [])
        }

        var covered = [Bool](repeating: false, count: frameCount)
        var activeTotal = 0
        var coveredActive = 0

        for i in 0..<frameCount {
            let mid = (Double(i) + 0.5) * activity.frameDuration
            let isCov = contains(mid, in: intervals)
            covered[i] = isCov
            if activity.active[i] {
                activeTotal += 1
                if isCov {
                    coveredActive += 1
                }
            }
        }

        let coverage = activeTotal == 0 ? 1.0 : Double(coveredActive) / Double(activeTotal)

        var gaps: [ClosedRange<Double>] = []
        var i = 0
        while i < frameCount {
            if covered[i] {
                i += 1
                continue
            }
            var j = i
            while j + 1 < frameCount && !covered[j + 1] {
                j += 1
            }

            if let firstActive = (i...j).first(where: { activity.active[$0] }),
               let lastActive = (i...j).last(where: { activity.active[$0] }) {
                let start = Double(firstActive) * activity.frameDuration
                let end = Double(lastActive + 1) * activity.frameDuration
                let totalFrames = lastActive - firstActive + 1
                let activeFrames = (firstActive...lastActive).reduce(0) { $0 + (activity.active[$1] ? 1 : 0) }
                if (end - start) >= 8.0 && activeFrames * 2 >= totalFrames {
                    gaps.append(start...end)
                }
            }

            i = j + 1
        }

        return CoverageReport(coverage: coverage, gaps: gaps)
    }

    private static func coveredIntervals(from segments: [TranscriptSegment]) -> [ClosedRange<Double>] {
        var raw: [ClosedRange<Double>] = []
        for seg in segments {
            guard seg.isGap != true, !seg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            if let words = seg.words, !words.isEmpty {
                for w in words {
                    raw.append((w.start - 0.5)...(w.end + 0.5))
                }
            } else {
                raw.append(seg.timestamp...seg.endTimestamp)
            }
        }
        guard !raw.isEmpty else { return [] }
        raw.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Double>] = [raw[0]]
        for interval in raw.dropFirst() {
            let last = merged[merged.count - 1]
            if interval.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, interval.upperBound)
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    private static func contains(_ value: Double, in intervals: [ClosedRange<Double>]) -> Bool {
        var low = 0
        var high = intervals.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let r = intervals[mid]
            if value < r.lowerBound {
                high = mid - 1
            } else if value > r.upperBound {
                low = mid + 1
            } else {
                return true
            }
        }
        return false
    }
}
