import Foundation

public final class SettingsStore: @unchecked Sendable {
    public static let defaultKey = "com.internalsoundrecorder.settings"

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = SettingsStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> RecordingSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(RecordingSettings.self, from: data) else {
            return .default
        }
        return decoded.movedToTurboIfUntouched()
    }

    public func save(_ settings: RecordingSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
