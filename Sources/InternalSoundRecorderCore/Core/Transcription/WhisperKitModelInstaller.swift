import Foundation
@preconcurrency import WhisperKit

public final class WhisperKitModelInstaller: WhisperModelInstalling, @unchecked Sendable {
    public static let shared = WhisperKitModelInstaller()

    private actor PipelineCache {
        private var currentModel: WhisperModel?
        private var currentFolder: URL?
        private var currentKit: WhisperKit?
        private var inFlightModel: WhisperModel?
        private var inFlightFolder: URL?
        private var inFlightTask: Task<WhisperKit, Error>?

        func pipeline(for model: WhisperModel, folder: URL, base: URL) async throws -> WhisperKit {
            if currentModel == model, currentFolder == folder, let kit = currentKit {
                return kit
            }

            if inFlightModel == model, inFlightFolder == folder, let task = inFlightTask {
                return try await task.value
            }

            if let previousTask = inFlightTask {
                _ = try? await previousTask.value
            }

            if let oldKit = currentKit {
                await oldKit.unloadModels()
                currentKit = nil
                currentModel = nil
                currentFolder = nil
            }

            let task = Task<WhisperKit, Error> {
                let config = WhisperKitConfig(
                    modelFolder: folder.path,
                    tokenizerFolder: base,
                    verbose: false,
                    logLevel: .error,
                    prewarm: true,
                    load: true,
                    download: false
                )
                return try await WhisperKit(config)
            }
            inFlightModel = model
            inFlightFolder = folder
            inFlightTask = task

            do {
                let kit = try await task.value
                currentModel = model
                currentFolder = folder
                currentKit = kit
                inFlightTask = nil
                return kit
            } catch {
                inFlightTask = nil
                throw error
            }
        }

        func unloadIfMatching(_ model: WhisperModel) async {
            if currentModel == model, let kit = currentKit {
                await kit.unloadModels()
                currentKit = nil
                currentModel = nil
                currentFolder = nil
            }
        }
    }

    private let cache = PipelineCache()

    public init() {}

    public var baseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("InternalSoundRecorder/Models", isDirectory: true)
    }

    private func modelFolder(for model: WhisperModel) -> URL {
        baseDirectory
            .appendingPathComponent("models/argmaxinc/whisperkit-coreml/\(model.rawValue)", isDirectory: true)
    }

    private func legacyBaseFolder() -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return docs.appendingPathComponent("huggingface/models/argmaxinc/whisperkit-coreml/openai_whisper-base", isDirectory: true)
    }

    public func installedFolder(for model: WhisperModel) -> URL? {
        let dir = modelFolder(for: model)
        let marker = dir.appendingPathComponent(".installed")
        if FileManager.default.fileExists(atPath: marker.path) {
            return dir
        }

        if model == .base, let legacy = legacyBaseFolder() {
            let required = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
            let allExist = required.allSatisfy {
                FileManager.default.fileExists(atPath: legacy.appendingPathComponent($0).path)
            }
            if allExist {
                return legacy
            }
        }

        return nil
    }

    public func download(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let folder = try await WhisperKit.download(
            variant: model.rawValue,
            downloadBase: baseDirectory,
            progressCallback: { p in
                progress(p.fractionCompleted)
            }
        )
        let marker = folder.appendingPathComponent(".installed")
        try Data().write(to: marker)
        return folder
    }

    public func prepare(_ model: WhisperModel, folder: URL) async throws {
        _ = try await pipeline(for: model, folder: folder)
    }

    public func pipeline(for model: WhisperModel, folder: URL) async throws -> WhisperKit {
        try await cache.pipeline(for: model, folder: folder, base: baseDirectory)
    }

    public func delete(_ model: WhisperModel) throws {
        let dir = modelFolder(for: model)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
        Task {
            await cache.unloadIfMatching(model)
        }
    }
}
