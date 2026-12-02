import Foundation
import AVFoundation

public enum AudioFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case m4aAAC = "M4A (AAC, Fragmented)"
    case wavPCM = "WAV (Uncompressed PCM)"
    case cafLossless = "CAF (Core Audio Format)"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .m4aAAC: return "m4a"
        case .wavPCM: return "wav"
        case .cafLossless: return "caf"
        }
    }

    public var avFileType: AVFileType {
        switch self {
        case .m4aAAC: return .m4a
        case .wavPCM: return .wav
        case .cafLossless: return .caf
        }
    }

    public var description: String {
        switch self {
        case .m4aAAC:
            return "Highly compatible, crash-resistant fragmented MP4/AAC. Small file size."
        case .wavPCM:
            return "Industry-standard uncompressed audio. Larger file size."
        case .cafLossless:
            return "Apple 64-bit Core Audio Format, naturally immune to unfinalized header corruption."
        }
    }
}

public enum StemRecordingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case mixedOnly = "Single Unified Master Track (Recommended)"
    case separateStems = "Separate Stems (Master + Isolated Mic & System Files)"

    public var id: String { rawValue }

    public var description: String {
        switch self {
        case .mixedOnly:
            return "Saves one perfectly balanced stereo audio file ready for instant listening and sharing."
        case .separateStems:
            return "Saves the master file PLUS isolated _system.m4a and _mic.m4a files for audio editing in Logic/Audacity."
        }
    }
}

public enum CaptureTargetMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case allSystem = "All System Audio (Entire Mac)"
    case specificApps = "Selected Apps Only"

    public var id: String { rawValue }

    public var description: String {
        switch self {
        case .allSystem:
            return "Records all sound playing across your Mac, regardless of app."
        case .specificApps:
            return "Records only chosen applications (e.g. MS Teams, Zoom), filtering out Spotify or Slack notification dings."
        }
    }
}

public enum TranscriptionEngine: String, CaseIterable, Codable, Sendable {
    case whisper = "whisper"
    case apple = "apple"

    public var displayName: String {
        switch self {
        case .whisper: return "Whisper (recommended)"
        case .apple: return "Apple Speech (fast, one language per recording)"
        }
    }
}

public enum RecordingQuality: String, Codable, CaseIterable, Identifiable, Sendable {
    case music
    case meeting

    public var id: String { rawValue }

    public var channelCount: Int {
        switch self {
        case .music: return 2
        case .meeting: return 1
        }
    }

    public var aacBitRate: Int {
        switch self {
        case .music: return 256_000
        case .meeting: return 96_000
        }
    }

    public var displayName: String {
        switch self {
        case .music: return "Music and system audio (stereo, 256 kbps)"
        case .meeting: return "Meetings (mono, 96 kbps, about 3× smaller)"
        }
    }
}

public struct RecordingSettings: Codable, Equatable, Sendable {
    public var saveDirectory: URL
    public var audioFormat: AudioFormat
    public var sampleRate: Double
    public var channelCount: Int
    public var fragmentIntervalSeconds: Double
    public var aacBitRate: Int
    public var includeMicrophone: Bool
    public var systemVolume: Float
    public var microphoneVolume: Float
    public var stemMode: StemRecordingMode
    public var targetMode: CaptureTargetMode
    public var targetAppBundleIDs: [String]
    public var autoTranscribe: Bool
    public var transcriptionEngine: TranscriptionEngine
    public var whisperModel: String
    public var language: TranscriptionLanguage
    public var modelChosenByUser: Bool
    public var turboPromptDismissed: Bool
    public var writeAINotes: Bool

    public init(
        saveDirectory: URL? = nil,
        audioFormat: AudioFormat = .m4aAAC,
        sampleRate: Double = 48000.0,
        channelCount: Int = 2,
        fragmentIntervalSeconds: Double = 2.0,
        aacBitRate: Int = 256000,
        includeMicrophone: Bool = true,
        systemVolume: Float = 1.0,
        microphoneVolume: Float = 1.0,
        stemMode: StemRecordingMode = .mixedOnly,
        targetMode: CaptureTargetMode = .allSystem,
        targetAppBundleIDs: [String] = [],
        autoTranscribe: Bool = true,
        transcriptionEngine: TranscriptionEngine = .whisper,
        whisperModel: String = WhisperModel.turbo.rawValue,
        language: TranscriptionLanguage = .auto,
        modelChosenByUser: Bool = false,
        turboPromptDismissed: Bool = false,
        writeAINotes: Bool = true
    ) {
        if let saveDirectory = saveDirectory {
            self.saveDirectory = saveDirectory
        } else {
            let musicURL = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.saveDirectory = musicURL.appendingPathComponent("InternalSoundRecordings", isDirectory: true)
        }
        self.audioFormat = audioFormat
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.fragmentIntervalSeconds = fragmentIntervalSeconds
        self.aacBitRate = aacBitRate
        self.includeMicrophone = includeMicrophone
        self.systemVolume = systemVolume
        self.microphoneVolume = microphoneVolume
        self.stemMode = stemMode
        self.targetMode = targetMode
        self.targetAppBundleIDs = targetAppBundleIDs
        self.autoTranscribe = autoTranscribe
        self.transcriptionEngine = transcriptionEngine
        self.whisperModel = whisperModel
        self.language = language
        self.modelChosenByUser = modelChosenByUser
        self.turboPromptDismissed = turboPromptDismissed
        self.writeAINotes = writeAINotes
    }

    public init(from decoder: Decoder) throws {
        let d = RecordingSettings.default
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.saveDirectory = (try? c.decodeIfPresent(URL.self, forKey: .saveDirectory)) ?? d.saveDirectory
        self.audioFormat = (try? c.decodeIfPresent(AudioFormat.self, forKey: .audioFormat)) ?? d.audioFormat
        self.sampleRate = (try? c.decodeIfPresent(Double.self, forKey: .sampleRate)) ?? d.sampleRate
        self.channelCount = (try? c.decodeIfPresent(Int.self, forKey: .channelCount)) ?? d.channelCount
        self.fragmentIntervalSeconds = (try? c.decodeIfPresent(Double.self, forKey: .fragmentIntervalSeconds)) ?? d.fragmentIntervalSeconds
        self.aacBitRate = (try? c.decodeIfPresent(Int.self, forKey: .aacBitRate)) ?? d.aacBitRate
        self.includeMicrophone = (try? c.decodeIfPresent(Bool.self, forKey: .includeMicrophone)) ?? d.includeMicrophone
        self.systemVolume = (try? c.decodeIfPresent(Float.self, forKey: .systemVolume)) ?? d.systemVolume
        self.microphoneVolume = (try? c.decodeIfPresent(Float.self, forKey: .microphoneVolume)) ?? d.microphoneVolume
        self.stemMode = (try? c.decodeIfPresent(StemRecordingMode.self, forKey: .stemMode)) ?? d.stemMode
        self.targetMode = (try? c.decodeIfPresent(CaptureTargetMode.self, forKey: .targetMode)) ?? d.targetMode
        self.targetAppBundleIDs = (try? c.decodeIfPresent([String].self, forKey: .targetAppBundleIDs)) ?? d.targetAppBundleIDs
        self.autoTranscribe = (try? c.decodeIfPresent(Bool.self, forKey: .autoTranscribe)) ?? d.autoTranscribe
        self.transcriptionEngine = (try? c.decodeIfPresent(TranscriptionEngine.self, forKey: .transcriptionEngine)) ?? d.transcriptionEngine
        self.whisperModel = (try? c.decodeIfPresent(String.self, forKey: .whisperModel)) ?? d.whisperModel
        self.language = (try? c.decodeIfPresent(TranscriptionLanguage.self, forKey: .language)) ?? d.language
        self.modelChosenByUser = (try? c.decodeIfPresent(Bool.self, forKey: .modelChosenByUser)) ?? d.modelChosenByUser
        self.turboPromptDismissed = (try? c.decodeIfPresent(Bool.self, forKey: .turboPromptDismissed)) ?? d.turboPromptDismissed
        self.writeAINotes = (try? c.decodeIfPresent(Bool.self, forKey: .writeAINotes)) ?? d.writeAINotes
    }

    public func movedToTurboIfUntouched() -> RecordingSettings {
        guard whisperModel == WhisperModel.base.rawValue && !modelChosenByUser else {
            return self
        }
        var copy = self
        copy.whisperModel = WhisperModel.turbo.rawValue
        return copy
    }

    public var quality: RecordingQuality {
        get {
            (channelCount == 1 && aacBitRate <= 96_000) ? .meeting : .music
        }
        set {
            channelCount = newValue.channelCount
            aacBitRate = newValue.aacBitRate
        }
    }

    public static let `default` = RecordingSettings()
}
