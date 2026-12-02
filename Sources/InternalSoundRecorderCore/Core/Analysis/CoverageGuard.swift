import Foundation

public protocol SpanTranscribing: Sendable {
    func transcribe(start: Double, end: Double) async throws -> [TranscriptSegment]
}

public struct GuardedTranscript: Sendable {
    public let segments: [TranscriptSegment]
    public let report: CoverageReport
    public let recoveredGaps: Int

    public init(segments: [TranscriptSegment], report: CoverageReport, recoveredGaps: Int) {
        self.segments = segments
        self.report = report
        self.recoveredGaps = recoveredGaps
    }
}

public enum CoverageGuard {
    public static func fill(
        segments: [TranscriptSegment],
        activity: AudioActivity,
        using transcriber: any SpanTranscribing
    ) async -> GuardedTranscript {
        let initialReport = TranscriptCoverage.report(activity: activity, segments: segments)
        var merged = segments
        var recoveredGaps = 0

        for gap in initialReport.gaps {
            let paddedStart = max(0, gap.lowerBound - 2.0)
            let paddedEnd = min(activity.duration, gap.upperBound + 2.0)

            var recovered: [TranscriptSegment] = []
            if let raw = try? await transcriber.transcribe(start: paddedStart, end: paddedEnd) {
                let cleaned = TranscriptPostProcessor.process(raw)
                recovered = cleaned.filter { seg in
                    let mid = (seg.timestamp + seg.endTimestamp) / 2.0
                    return gap.contains(mid)
                }
            }

            if !recovered.isEmpty {
                merged.append(contentsOf: recovered)
                recoveredGaps += 1
            } else {
                merged.append(TranscriptSegment(
                    timestamp: gap.lowerBound,
                    duration: gap.upperBound - gap.lowerBound,
                    text: "",
                    isGap: true
                ))
            }
        }

        merged.sort { $0.timestamp < $1.timestamp }
        let finalReport = TranscriptCoverage.report(activity: activity, segments: merged)
        return GuardedTranscript(segments: merged, report: finalReport, recoveredGaps: recoveredGaps)
    }
}
