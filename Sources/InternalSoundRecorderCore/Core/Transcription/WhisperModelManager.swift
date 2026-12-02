import Foundation
import Combine

@MainActor
public final class WhisperModelManager: ObservableObject {
    public enum State: Equatable, Sendable {
        case notInstalled
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    @Published private var states: [WhisperModel: State] = [:]
    private var tasks: [WhisperModel: Task<Void, Never>] = [:]
    private let installer: any WhisperModelInstalling

    public init(installer: any WhisperModelInstalling = WhisperKitModelInstaller.shared) {
        self.installer = installer
        for model in WhisperModel.allCases {
            states[model] = installer.installedFolder(for: model) != nil ? .ready : .notInstalled
        }
    }

    public func state(of model: WhisperModel) -> State {
        states[model] ?? .notInstalled
    }

    public func install(_ model: WhisperModel) async {
        if let existing = tasks[model] {
            await existing.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.tasks[model] = nil }
            do {
                let folder: URL
                if let installed = self.installer.installedFolder(for: model) {
                    folder = installed
                } else {
                    self.states[model] = .downloading(0)
                    folder = try await self.installer.download(model) { [weak self] fraction in
                        Task { @MainActor [weak self] in
                            guard let self, case .downloading(let current) = self.states[model] else { return }
                            let clamped = min(1.0, max(current, fraction))
                            self.states[model] = .downloading(clamped)
                        }
                    }
                }
                try Task.checkCancellation()
                self.states[model] = .preparing
                try await self.installer.prepare(model, folder: folder)
                try Task.checkCancellation()
                self.states[model] = .ready
            } catch is CancellationError {
                self.states[model] = self.installer.installedFolder(for: model) != nil ? .ready : .notInstalled
            } catch {
                self.states[model] = .failed(error.localizedDescription)
            }
        }

        tasks[model] = task
        await task.value
    }

    public func cancel(_ model: WhisperModel) {
        tasks[model]?.cancel()
        tasks[model] = nil
        states[model] = .notInstalled
    }

    public func delete(_ model: WhisperModel) {
        tasks[model]?.cancel()
        tasks[model] = nil
        try? installer.delete(model)
        states[model] = .notInstalled
    }

    public func modelForTranscription(preferred: WhisperModel) -> WhisperModel? {
        if installer.installedFolder(for: preferred) != nil {
            return preferred
        }
        if installer.installedFolder(for: .turbo) != nil {
            return .turbo
        }
        if installer.installedFolder(for: .base) != nil {
            return .base
        }
        return nil
    }
}
