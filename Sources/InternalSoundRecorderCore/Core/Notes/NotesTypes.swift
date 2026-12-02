import Foundation

public struct NotesActionItem: Equatable, Sendable {
    public var task: String
    public var owner: String?
    public var timestamp: TimeInterval?

    public init(task: String, owner: String? = nil, timestamp: TimeInterval? = nil) {
        self.task = task
        self.owner = owner
        self.timestamp = timestamp
    }
}

public struct NotesTopic: Equatable, Sendable {
    public var title: String
    public var timestamp: TimeInterval

    public init(title: String, timestamp: TimeInterval) {
        self.title = title
        self.timestamp = timestamp
    }
}

public struct ChunkNotes: Equatable, Sendable {
    public var summary: [String]
    public var decisions: [String]
    public var actionItems: [NotesActionItem]
    public var openQuestions: [String]
    public var topics: [NotesTopic]

    public init(
        summary: [String] = [],
        decisions: [String] = [],
        actionItems: [NotesActionItem] = [],
        openQuestions: [String] = [],
        topics: [NotesTopic] = []
    ) {
        self.summary = summary
        self.decisions = decisions
        self.actionItems = actionItems
        self.openQuestions = openQuestions
        self.topics = topics
    }
}

public struct MeetingNotes: Equatable, Sendable {
    public var summary: [String]
    public var decisions: [String]
    public var actionItems: [NotesActionItem]
    public var openQuestions: [String]
    public var topics: [NotesTopic]
    public var skippedRanges: [ClosedRange<TimeInterval>]

    public init(
        summary: [String] = [],
        decisions: [String] = [],
        actionItems: [NotesActionItem] = [],
        openQuestions: [String] = [],
        topics: [NotesTopic] = [],
        skippedRanges: [ClosedRange<TimeInterval>] = []
    ) {
        self.summary = summary
        self.decisions = decisions
        self.actionItems = actionItems
        self.openQuestions = openQuestions
        self.topics = topics
        self.skippedRanges = skippedRanges
    }
}

public enum NotesModelError: Error, Equatable, Sendable {
    case contextTooLarge
    case refused
    case unavailable(String)
    case failed(String)
}

public protocol NotesModel: Sendable {
    var maxChunkCharacters: Int { get }
    func summarize(chunk: String, languageCode: String) async throws -> ChunkNotes
    func condense(_ bullets: [String], to maximum: Int, languageCode: String) async throws -> [String]
}

public enum NotesOutcome: Equatable, Sendable {
    case notes(MeetingNotes)
    case unavailable(reason: String)
}

public struct NotesHeader: Sendable {
    public let recordingName: String
    public let recordedAt: Date?
    public let duration: TimeInterval?
    public let languages: String?
    public let engine: String?
    public let coverage: Double?

    public init(
        recordingName: String,
        recordedAt: Date? = nil,
        duration: TimeInterval? = nil,
        languages: String? = nil,
        engine: String? = nil,
        coverage: Double? = nil
    ) {
        self.recordingName = recordingName
        self.recordedAt = recordedAt
        self.duration = duration
        self.languages = languages
        self.engine = engine
        self.coverage = coverage
    }
}
