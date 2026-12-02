import Foundation

public enum WhisperModel: String, CaseIterable, Codable, Identifiable, Sendable {
    case turbo = "openai_whisper-large-v3-v20240930_turbo"
    case base = "openai_whisper-base"

    public var id: String { rawValue }

    public init(setting: String) {
        self = WhisperModel(rawValue: setting) ?? .base
    }

    public var engineName: String {
        switch self {
        case .turbo: return "Whisper Large v3 Turbo"
        case .base: return "Whisper Base"
        }
    }

    public var pickerTitle: String {
        switch self {
        case .turbo: return "Large v3 Turbo (recommended, 1.6 GB)"
        case .base: return "Base (150 MB, mainly English)"
        }
    }
}

public protocol WhisperModelInstalling: Sendable {
    func installedFolder(for model: WhisperModel) -> URL?
    func download(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func prepare(_ model: WhisperModel, folder: URL) async throws
    func delete(_ model: WhisperModel) throws
}
