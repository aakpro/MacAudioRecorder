# Phase 7: Turbo model (v1.14.0)

**Goal:** Whisper Large v3 Turbo becomes the recommended model, with a visible download, safe storage and no surprises. Base stays as the small option.

**Read:** `SpeechTranscriptionService.swift` (Whisper part), `RecordingManager.swift`, `RecordingSettings.swift`, `SettingsView.swift` (transcription section), `MenuBarContentView.swift`, `InternalSoundRecorderApp.swift`, `Sources/TranscribeEval/main.swift`.

## 1. `Core/Transcription/WhisperModel.swift` (new)

```swift
public enum WhisperModel: String, CaseIterable, Codable, Identifiable, Sendable {
    case turbo = "openai_whisper-large-v3-v20240930_turbo"
    case base = "openai_whisper-base"
    public init(setting: String)         // exact match, anything else (tiny, small, …) is .base
    public var engineName: String        // "Whisper Large v3 Turbo", "Whisper Base"
    public var pickerTitle: String       // "Large v3 Turbo (recommended, 1.6 GB)", "Base (150 MB, mainly English)"
}
public protocol WhisperModelInstalling: Sendable {
    func installedFolder(for model: WhisperModel) -> URL?
    func download(_ model: WhisperModel, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func prepare(_ model: WhisperModel, folder: URL) async throws
    func delete(_ model: WhisperModel) throws
}
```

## 2. `WhisperKitModelInstaller` (new, the real one, `static let shared`)

- Base folder: `~/Library/Application Support/InternalSoundRecorder/Models` (create it). WhisperKit puts a model in `<base>/models/argmaxinc/whisperkit-coreml/<rawValue>`.
- `download`: `WhisperKit.download(variant: model.rawValue, downloadBase: base, progressCallback:)`, then write an empty `.installed` file into the model folder.
- `installedFolder`: the folder only if `.installed` exists (an interrupted download does not count). For `.base` also accept the old location `~/Documents/huggingface/models/argmaxinc/whisperkit-coreml/openai_whisper-base` if it contains `AudioEncoder.mlmodelc`, `TextDecoder.mlmodelc` and `MelSpectrogram.mlmodelc`. Look there only when the new location has no base model.
- `prepare`: loads the pipeline (next point).
- `delete`: only inside our base folder. Never touch `~/Documents`.

**Pipeline cache.** One loaded model at a time, in one place. Load with `WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: base, verbose: false, logLevel: .error, prewarm: true, load: true, download: false)`. Two callers at once must load it once. Loading another model first unloads the old one (`unloadModels()`). Replace `getWhisperKit` and `WhisperCache`. `WhisperKit(model:)` must no longer appear.

## 3. `WhisperModelManager` (new)

```swift
@MainActor public final class WhisperModelManager: ObservableObject {
    public enum State: Equatable, Sendable { case notInstalled, downloading(Double), preparing, ready, failed(String) }
    public init(installer: any WhisperModelInstalling)
    public func state(of model: WhisperModel) -> State
    public func install(_ model: WhisperModel) async
    public func cancel(_ model: WhisperModel)
    public func delete(_ model: WhisperModel)
    public func modelForTranscription(preferred: WhisperModel) -> WhisperModel?
}
```
- States are `@Published`. At init an installed model is `ready`, otherwise `notInstalled`.
- `install`: skip the download if installed; `downloading` → `preparing` → `ready`. Any error: `failed(error.localizedDescription)`. A finished download stays when preparing fails. Calling it again retries. A second call while one is running does nothing.
- Progress arrives late and on other threads: apply it only while the state is still `downloading`, and never let it go backwards.
- `cancel` ends in `notInstalled`.
- `modelForTranscription` asks the installer every time: the preferred model, else any installed one (turbo before base), else `nil`.

## 4. Settings

- Default `whisperModel` is turbo. `RecordingSettings.movedToTurboIfUntouched()` returns a copy with turbo when the model is base **and** `modelChosenByUser` is false; `SettingsStore.load()` applies it.
- Add `turboPromptDismissed: Bool = false`.

## 5. Using it

- `RecordingManager` owns `modelManager` and passes `modelForTranscription(preferred: WhisperModel(setting: settings.whisperModel))` to the service. `nil` means: download base through the installer, as today. Publish the manager's changes so the views update.
- `TranscriptionResult` gets `engineDescription: String? = nil` (last init parameter so far). Whisper sets `model.engineName`. The notes show `**Engine**: …` after the language line.
- At launch, if the chosen model is installed, prepare it in the background (`.task` on the menu bar label, priority utility), so the one-minute first compile does not hit the first meeting.

## 6. UI

- Settings: picker with both models; below it the state with Download, a progress bar with Cancel, "Preparing…", the error with Retry, or Delete.
- Menu: when turbo is chosen, not installed and not dismissed: "Better transcription: download Large v3 Turbo (1.6 GB)" with Download and Not now.

## 7. TranscribeEval

`--model` uses `WhisperModel(setting:)` and the shared installer. If the model is missing, download it and print one line before and after.

## Step E also asks for

> Please also run `make eval` and then `make eval MODEL=openai_whisper-large-v3-v20240930_turbo`. The second one downloads 1.6 GB once. Paste both tables.

Turbo must have: en, de and en_far 0 lost; mix and mix_far **fewer** lost sentences than base in the same run; overlaps and long lines 0 in every row. Otherwise STOP and report the two tables.

## Own tests to add

Progress after `ready` is ignored. `install` twice at the same time downloads once.

## Don't

Download anything yourself. Offer the 632 MB variant (untested).

## User looks at once

Download turbo in Settings: progress, Cancel and Delete work.

## Release notes: bullets

- Whisper Large v3 Turbo: much better German, mixed-language and quiet-room transcription. Download it once in Settings (1.6 GB).
- Models are stored in Application Support instead of Documents.
- The notes name the engine that was used.

## Done when

`Scripts/check.sh 7` passes, the user says passed, both tables are within the limits and in the PR, v1.14.0 is a pre-release.
