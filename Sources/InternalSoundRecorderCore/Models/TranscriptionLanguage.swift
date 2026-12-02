import Foundation

public enum TranscriptionLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case english = "en"
    case german = "de"
    case farsi = "fa"

    public var id: String { rawValue }

    public var whisperCode: String? {
        self == .auto ? nil : rawValue
    }

    public var displayName: String {
        switch self {
        case .auto: return "Auto (English, German, Farsi)"
        case .english: return "English"
        case .german: return "German"
        case .farsi: return "Farsi"
        }
    }
}
