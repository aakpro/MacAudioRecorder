import Foundation

public struct EngineRunResult: Sendable {
    public let segments: [TranscriptSegment]
    public let engineDescription: String

    public init(segments: [TranscriptSegment], engineDescription: String) {
        self.segments = segments
        self.engineDescription = engineDescription
    }
}

public enum EngineRunner {
    public static func run(
        steps: [EngineStep],
        _ body: (EngineStep) async throws -> [TranscriptSegment]
    ) async throws -> EngineRunResult {
        var failures: [String] = []
        for step in steps {
            do {
                let segments = try await body(step)
                let description = EngineSelector.description(of: step, failures: failures)
                return EngineRunResult(segments: segments, engineDescription: description)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let name = EngineSelector.description(of: step, failures: [])
                failures.append("\(name): \(error.localizedDescription)")
            }
        }
        throw TranscriptionError.allEnginesFailed(failures)
    }
}
