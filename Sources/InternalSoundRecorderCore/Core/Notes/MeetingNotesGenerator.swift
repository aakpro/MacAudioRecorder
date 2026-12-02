import Foundation

public final class MeetingNotesGenerator: Sendable {
    private let model: any NotesModel

    public init(model: any NotesModel) {
        self.model = model
    }

    public func generate(
        segments: [TranscriptSegment],
        markers: [MarkerItem],
        languageCode: String
    ) async -> NotesOutcome {
        let chunks = NotesChunker.chunks(segments, markers: markers, maxCharacters: model.maxChunkCharacters)
        guard !chunks.isEmpty else {
            return .unavailable(reason: "No speech was transcribed.")
        }

        var chunkResults: [ChunkNotes] = []
        var skippedRanges: [ClosedRange<TimeInterval>] = []

        for chunk in chunks {
            let lines = chunk.text.components(separatedBy: "\n")
            do {
                let notes = try await summarizeChunk(
                    lines: lines,
                    range: chunk.range,
                    depth: 0,
                    languageCode: languageCode,
                    skippedRanges: &skippedRanges
                )
                chunkResults.append(contentsOf: notes)
            } catch NotesModelError.unavailable(let reason) {
                return .unavailable(reason: reason)
            } catch {
                skippedRanges.append(chunk.range)
            }
        }

        guard !chunkResults.isEmpty else {
            return .unavailable(reason: "The model could not summarize this meeting.")
        }

        var summary = mergeUnique(chunkResults.flatMap(\.summary))
        if summary.count > 8 {
            if let condensed = try? await model.condense(summary, to: 8, languageCode: languageCode),
               !condensed.isEmpty {
                summary = mergeUnique(condensed)
            } else {
                summary = Array(mergeUnique(chunkResults.flatMap { Array($0.summary.prefix(2)) }).prefix(12))
            }
        }

        let decisions = mergeUnique(chunkResults.flatMap(\.decisions))
        let openQuestions = mergeUnique(chunkResults.flatMap(\.openQuestions))
        let actionItems = mergeActionItems(chunkResults.flatMap(\.actionItems))
        let topics = mergeTopics(chunkResults.flatMap(\.topics))

        return .notes(MeetingNotes(
            summary: summary,
            decisions: decisions,
            actionItems: actionItems,
            openQuestions: openQuestions,
            topics: topics,
            skippedRanges: skippedRanges
        ))
    }

    private func summarizeChunk(
        lines: [String],
        range: ClosedRange<TimeInterval>,
        depth: Int,
        languageCode: String,
        skippedRanges: inout [ClosedRange<TimeInterval>]
    ) async throws -> [ChunkNotes] {
        let text = lines.joined(separator: "\n")
        do {
            let raw = try await model.summarize(chunk: text, languageCode: languageCode)
            return [validate(raw, against: text, range: range)]
        } catch NotesModelError.unavailable(let reason) {
            throw NotesModelError.unavailable(reason)
        } catch NotesModelError.contextTooLarge {
            if depth < 3 && lines.count > 1 {
                let mid = lines.count / 2
                let firstHalf = try await summarizeChunk(
                    lines: Array(lines[..<mid]),
                    range: range,
                    depth: depth + 1,
                    languageCode: languageCode,
                    skippedRanges: &skippedRanges
                )
                let secondHalf = try await summarizeChunk(
                    lines: Array(lines[mid...]),
                    range: range,
                    depth: depth + 1,
                    languageCode: languageCode,
                    skippedRanges: &skippedRanges
                )
                return firstHalf + secondHalf
            }
            skippedRanges.append(range)
            return []
        } catch {
            skippedRanges.append(range)
            return []
        }
    }

    private func validate(_ raw: ChunkNotes, against chunkText: String, range: ClosedRange<TimeInterval>) -> ChunkNotes {
        let summary = raw.summary.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let decisions = raw.decisions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let openQuestions = raw.openQuestions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        let actionItems: [NotesActionItem] = raw.actionItems.compactMap { item in
            let task = item.task.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !task.isEmpty else { return nil }
            let trimmedOwner = item.owner?.trimmingCharacters(in: .whitespacesAndNewlines)
            let validOwner: String?
            if let o = trimmedOwner, !o.isEmpty, chunkText.localizedCaseInsensitiveContains(o) {
                validOwner = o
            } else {
                validOwner = nil
            }
            let validTime: TimeInterval?
            if let t = item.timestamp, range.contains(t) {
                validTime = t
            } else {
                validTime = nil
            }
            return NotesActionItem(task: task, owner: validOwner, timestamp: validTime)
        }

        let topics: [NotesTopic] = raw.topics.compactMap { topic in
            let title = topic.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, range.contains(topic.timestamp) else { return nil }
            return NotesTopic(title: title, timestamp: topic.timestamp)
        }

        return ChunkNotes(
            summary: summary,
            decisions: decisions,
            actionItems: actionItems,
            openQuestions: openQuestions,
            topics: topics
        )
    }

    private func mergeUnique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = normalizeKey(trimmed)
            if seen.insert(key).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    private func mergeActionItems(_ items: [NotesActionItem]) -> [NotesActionItem] {
        var seen = Set<String>()
        var out: [NotesActionItem] = []
        for item in items {
            let key = normalizeKey(item.task)
            if seen.insert(key).inserted {
                out.append(item)
            }
        }
        return out
    }

    private func mergeTopics(_ items: [NotesTopic]) -> [NotesTopic] {
        var seen = Set<String>()
        var out: [NotesTopic] = []
        for item in items {
            let key = normalizeKey(item.title)
            if seen.insert(key).inserted {
                out.append(item)
            }
        }
        return out
    }

    private func normalizeKey(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
