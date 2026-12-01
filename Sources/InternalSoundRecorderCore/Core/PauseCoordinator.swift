import Foundation

public enum PauseReason: Equatable, Sendable {
    case user
    case systemSleep
}

public struct PauseCoordinator: Sendable {
    public enum WriterAction: Equatable, Sendable {
        case none
        case pause
        case resume
    }

    public struct Outcome: Equatable, Sendable {
        public let status: RecordingStatus
        public let writerAction: WriterAction

        public init(status: RecordingStatus, writerAction: WriterAction) {
            self.status = status
            self.writerAction = writerAction
        }
    }

    public private(set) var reason: PauseReason?

    public init() {}

    public mutating func reset() {
        reason = nil
    }

    public mutating func userPaused(status: RecordingStatus) -> Outcome {
        guard status == .recording else {
            return Outcome(status: status, writerAction: .none)
        }
        reason = .user
        return Outcome(status: .paused, writerAction: .pause)
    }

    public mutating func userResumed(status: RecordingStatus) -> Outcome {
        guard status == .paused else {
            return Outcome(status: status, writerAction: .none)
        }
        reason = nil
        return Outcome(status: .recording, writerAction: .resume)
    }

    public mutating func systemWillSleep(status: RecordingStatus) -> Outcome {
        guard status == .recording else {
            return Outcome(status: status, writerAction: .none)
        }
        reason = .systemSleep
        return Outcome(status: .paused, writerAction: .pause)
    }

    public mutating func systemDidWake(status: RecordingStatus) -> Outcome {
        guard reason == .systemSleep else {
            return Outcome(status: status, writerAction: .none)
        }
        reason = nil
        let nextStatus: RecordingStatus = (status == .paused) ? .recording : status
        return Outcome(status: nextStatus, writerAction: .resume)
    }

    public func statusAfterRecovery() -> RecordingStatus {
        reason == nil ? .recording : .paused
    }
}
