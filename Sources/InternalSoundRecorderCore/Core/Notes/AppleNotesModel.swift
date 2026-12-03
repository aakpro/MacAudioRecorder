import Foundation
#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26.0, *)
@Generable
private struct GenerableActionItem {
    @Guide(description: "Concrete action or task mentioned in the transcript")
    var task: String
    @Guide(description: "Person responsible, only if explicitly named in the transcript")
    var owner: String?
    @Guide(description: "Timestamp in MM:SS format of the line where this item was mentioned")
    var timestamp: String?
}

@available(macOS 26.0, *)
@Generable
private struct GenerableTopic {
    @Guide(description: "Short topic title")
    var title: String
    @Guide(description: "Timestamp in MM:SS format where the topic starts")
    var timestamp: String
}

@available(macOS 26.0, *)
@Generable
private struct GenerableChunkNotes {
    @Guide(description: "Key summary bullets")
    var summary: [String]
    @Guide(description: "Explicit decisions made")
    var decisions: [String]
    @Guide(description: "Action items with optional owner and timestamp")
    var actionItems: [GenerableActionItem]
    @Guide(description: "Open questions left unresolved")
    var openQuestions: [String]
    @Guide(description: "Topics discussed with timestamps")
    var topics: [GenerableTopic]
}

@available(macOS 26.0, *)
@Generable
private struct GenerableCondensedBullets {
    var bullets: [String]
}

@available(macOS 26.0, *)
public final class AppleNotesModel: NotesModel, @unchecked Sendable {
    public let maxChunkCharacters: Int

    private init(maxChunkCharacters: Int) {
        self.maxChunkCharacters = maxChunkCharacters
    }

    public static func create(languageCode: String) -> Result<AppleNotesModel, NotesModelError> {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            break
        case .unavailable(.deviceNotEligible):
            return .failure(.unavailable("This Mac does not support Apple Intelligence."))
        case .unavailable(.appleIntelligenceNotEnabled):
            return .failure(.unavailable("Apple Intelligence is turned off."))
        case .unavailable(.modelNotReady):
            return .failure(.unavailable("Apple Intelligence model is still downloading."))
        @unknown default:
            return .failure(.unavailable("Apple Intelligence is unavailable."))
        }

        let locale = Locale(identifier: languageCode)
        guard model.supportsLocale(locale) else {
            let name = Locale(identifier: "en_US").localizedString(forLanguageCode: languageCode) ?? languageCode
            return .failure(.unavailable("Apple's model does not support \(name)."))
        }

        let chunkLimit = max(2_000, Int(Double(model.contextSize - 1_500) * 2.5))
        return .success(AppleNotesModel(maxChunkCharacters: chunkLimit))
    }

    public func summarize(chunk: String, languageCode: String) async throws -> ChunkNotes {
        let langName = Locale(identifier: "en_US").localizedString(forLanguageCode: languageCode) ?? "English"
        let instructions = "You write meeting notes from a transcript. Use only what the transcript says. Never invent names, owners, dates or numbers. Leave a list empty when the transcript has nothing for it. Do not try to fill lists. Give the time of the line you used. Write in \(langName). Keep technical terms as spoken."
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: 0.2)

        do {
            let response = try await session.respond(
                to: chunk,
                generating: GenerableChunkNotes.self,
                options: options
            )
            let g = response.content
            return ChunkNotes(
                summary: g.summary,
                decisions: g.decisions,
                actionItems: g.actionItems.map {
                    NotesActionItem(task: $0.task, owner: $0.owner, timestamp: Self.parseTimestamp($0.timestamp))
                },
                openQuestions: g.openQuestions,
                topics: g.topics.compactMap { topic in
                    guard let ts = Self.parseTimestamp(topic.timestamp) else { return nil }
                    return NotesTopic(title: topic.title, timestamp: ts)
                }
            )
        } catch {
            throw Self.mapError(error)
        }
    }

    public func condense(_ bullets: [String], to maximum: Int, languageCode: String) async throws -> [String] {
        let langName = Locale(identifier: "en_US").localizedString(forLanguageCode: languageCode) ?? "English"
        let session = LanguageModelSession(instructions: "Condense these meeting summary bullets into at most \(maximum) concise bullets in \(langName). Preserve facts and do not invent anything.")
        let options = GenerationOptions(temperature: 0.2)
        do {
            let prompt = bullets.map { "- \($0)" }.joined(separator: "\n")
            let response = try await session.respond(
                to: prompt,
                generating: GenerableCondensedBullets.self,
                options: options
            )
            return Array(response.content.bullets.prefix(maximum))
        } catch {
            throw Self.mapError(error)
        }
    }

    private static func parseTimestamp(_ text: String?) -> TimeInterval? {
        guard let text else { return nil }
        let clean = text.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        let parts = clean.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        } else if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        return nil
    }

    private static func mapError(_ error: Error) -> NotesModelError {
        if #available(macOS 27.0, *) {
            if let lmErr = error as? LanguageModelError {
                switch lmErr {
                case .contextSizeExceeded:
                    return .contextTooLarge
                case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale:
                    return .refused
                default:
                    return .failed(lmErr.localizedDescription)
                }
            }
            if let sysErr = error as? SystemLanguageModel.Error {
                switch sysErr {
                case .assetsUnavailable:
                    return .unavailable("Apple Intelligence assets are unavailable.")
                @unknown default:
                    return .failed(sysErr.localizedDescription)
                }
            }
        }
        if let genErr = error as? LanguageModelSession.GenerationError {
            switch genErr {
            case .exceededContextWindowSize:
                return .contextTooLarge
            case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale:
                return .refused
            case .assetsUnavailable:
                return .unavailable("Apple Intelligence assets are unavailable.")
            default:
                return .failed(genErr.localizedDescription)
            }
        }
        return .failed(error.localizedDescription)
    }
}
#endif
