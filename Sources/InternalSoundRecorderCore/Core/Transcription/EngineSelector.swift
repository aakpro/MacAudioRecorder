import Foundation

public enum EngineStep: Equatable, Sendable {
    case whisper(WhisperModel)
    case apple(locale: String)
}

public enum EngineSelector {
    public static func appleLocaleIdentifier(language: TranscriptionLanguage, userLocale: Locale) -> String? {
        let userLang = userLocale.language.languageCode?.identifier.lowercased()
        let userTag = userLocale.identifier.replacingOccurrences(of: "_", with: "-")

        switch language {
        case .english:
            return userLang == "en" ? userTag : "en-US"
        case .german:
            return userLang == "de" ? userTag : "de-DE"
        case .auto:
            if userLang == "en" || userLang == "de" {
                return userTag
            }
            return nil
        case .farsi:
            return nil
        }
    }

    public static func steps(
        preferred: TranscriptionEngine,
        language: TranscriptionLanguage,
        installedModels: [WhisperModel],
        preferredModel: WhisperModel,
        appleSpeechAvailable: Bool,
        userLocale: Locale
    ) -> [EngineStep] {
        let installedWhisper: WhisperModel?
        if installedModels.contains(preferredModel) {
            installedWhisper = preferredModel
        } else if installedModels.contains(.turbo) {
            installedWhisper = .turbo
        } else if installedModels.contains(.base) {
            installedWhisper = .base
        } else {
            installedWhisper = nil
        }

        let appleStep: EngineStep?
        if appleSpeechAvailable, let locale = appleLocaleIdentifier(language: language, userLocale: userLocale) {
            appleStep = .apple(locale: locale)
        } else {
            appleStep = nil
        }

        if let installedWhisper {
            let whisperStep = EngineStep.whisper(installedWhisper)
            switch preferred {
            case .whisper:
                return [whisperStep, appleStep].compactMap { $0 }
            case .apple:
                return [appleStep, whisperStep].compactMap { $0 }
            }
        } else {
            return [appleStep, .whisper(.base)].compactMap { $0 }
        }
    }

    public static func description(of step: EngineStep, failures: [String]) -> String {
        let baseName: String
        switch step {
        case .whisper(let model):
            baseName = model.engineName
        case .apple(let locale):
            baseName = "Apple Speech (\(locale))"
        }
        if failures.isEmpty {
            return baseName
        }
        return "\(baseName), because: \(failures.joined(separator: "; "))"
    }
}
