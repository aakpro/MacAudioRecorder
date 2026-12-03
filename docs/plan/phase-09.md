# Phase 9: Apple speech engine on macOS 26+ (v1.16.0)

**Goal:** a fast on-device engine and real fallback on macOS 26+, the old engine removed, every fallback visible, and the app linked against the current SDK. On macOS 14 and 15 the app keeps working with Whisper only.

**Read:** `SpeechTranscriptionService.swift`, `RecordingManager.swift`, `PermissionManager.swift`, `PermissionBannerView.swift`, `MenuBarContentView.swift`, `SettingsView.swift`, `RecordingSettings.swift`, `Scripts/bundle_app.sh`, `Sources/TranscribeEval/main.swift`.

## 1. `Core/Transcription/EngineSelector.swift` (new, pure)

```swift
public enum EngineStep: Equatable, Sendable { case whisper(WhisperModel), apple(locale: String) }
public enum EngineSelector {
    public static func appleLocaleIdentifier(language: TranscriptionLanguage, userLocale: Locale) -> String?
    public static func steps(preferred: TranscriptionEngine, language: TranscriptionLanguage, installedModels: [WhisperModel],
                             preferredModel: WhisperModel, appleSpeechAvailable: Bool, userLocale: Locale) -> [EngineStep]
    public static func description(of step: EngineStep, failures: [String]) -> String
}
```
`appleLocaleIdentifier` (BCP 47, for example `en-CA`): English or German: the user's locale if it has that language, else `en-US` or `de-DE`. Auto: the user's locale if its language is English or German, else `nil`. Farsi: `nil`. A wrong locale produces garbage, so never guess.

`steps`, with `W` = the preferred model if installed, else any installed model (turbo first), and `A` = the Apple step if available and the locale is not `nil`:

| Preferred | Whisper installed | No model installed |
|---|---|---|
| whisper | `W`, then `A` | `A`, then `.whisper(.base)` |
| apple | `A`, then `W` | `A`, then `.whisper(.base)` |

Leave `A` out when it does not exist. At most two steps.

`description`: the engine name (`Whisper Large v3 Turbo`, `Apple Speech (de-DE)`), and with failures `<name>, because: <failures joined with "; ">`.

## 2. `EngineRunner` (new)

```swift
public struct EngineRunResult: Sendable { public let segments: [TranscriptSegment]; public let engineDescription: String }
public enum EngineRunner {
    public static func run(steps: [EngineStep], _ body: (EngineStep) async throws -> [TranscriptSegment]) async throws -> EngineRunResult
}
```
Try the steps in order. A thrown error becomes a failure text `<engine name>: <localizedDescription>` and the next step runs. `CancellationError` is rethrown at once. An empty result is a success (silence). All failed: throw `TranscriptionError.allEnginesFailed([String])`, whose description contains every failure. `SpeechTranscriptionService.transcribe` uses it; there is no silent fallback any more. Keep coverage and the rest of the Whisper pipeline inside the Whisper step.

## 3. `Core/Transcription/AppleSpeechEngine.swift` (new, `@available(macOS 26.0, *)`)

This pattern ran on this Mac without any speech permission:
```swift
guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else { throw … }
let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
let analyzer = SpeechAnalyzer(modules: [transcriber])
let collector = Task { … for try await result in transcriber.results { … } … }
let file = try AVAudioFile(forReading: url)
if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) }
else { await analyzer.cancelAndFinishNow() }
```
- One segment per result: `result.range` gives the times. Words come from the runs of `result.text` that have `audioTimeRange`; keep their leading spaces. Skip empty text. `languageCode` is the language part of the locale.
- If analysis throws, cancel the collector and call `cancelAndFinishNow()`. It must never hang.
- Clean the segments with `TranscriptPostProcessor`. Compute coverage with `AudioActivityAnalyzer` and `TranscriptCoverage`; do not run the guard (it would mix engines).
- Availability: `if #available(macOS 26.0, *) { SpeechTranscriber.isAvailable } else { false }`.

## 4. Remove the old engine

Delete everything that uses `SFSpeech…`: recognition code, `RecognitionContext`, locale helpers, authorization, the speech parts of `PermissionManager` and of the permission banner, and the conditions in the menu and settings that asked for it. Keep `NSSpeechRecognitionUsageDescription` in `Info.plist`. Microphone and screen permissions stay exactly as they are.

## 5. UI

Engine picker: "Whisper (recommended)" and "Apple Speech (fast, one language per recording)". Below macOS 26 show only Whisper; a saved `.apple` behaves like Whisper. For Apple with Auto show which language will be used. If a fallback happened, set `lastTranscriptionError` to the engine description so the user sees it in the menu.

## 6. Current SDK

Today the app is marked as built with the macOS 14 SDK, so macOS 26+ runs it in compatibility mode. In `Scripts/bundle_app.sh` (the only script change allowed in this plan) add after `LINK_FLAGS=(…)`:
```bash
LINK_FLAGS+=(-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$(xcrun --sdk macosx --show-sdk-version)")
```
This was tried: both architectures build, minimum stays 14.0. `verify_app.sh` still checks it.

## 7. TranscribeEval

`--model apple` uses `AppleSpeechEngine`: locale `de-DE` for files whose name starts with `de`, otherwise `en-US`.

## Step E also asks for

> Please also run `make eval MODEL=apple` and paste the table.

Lost sentences at most: en 1, de 2, en_far 2 (measured 0, 0, 0). The mixed files are for information only: this engine handles one language.

## Own tests to add

`allEnginesFailed` lists every engine. A saved `.apple` with Apple unavailable gives Whisper steps.

## User looks at once

Open the menu and the settings on macOS 26+: the app now gets the current system design. Everything must be readable and clickable.

## Release notes: bullets

- New on macOS 26 and later: Apple's on-device speech engine, as a fast choice and as a fallback.
- The notes say which engine was used and why.
- The old 90-second Apple engine is gone. macOS 14 and 15 use Whisper.
- Native look on macOS 26 and later.

## Done when

`Scripts/check.sh 9` passes, the user says passed and has looked at the app, the table is in the PR, v1.16.0 is a pre-release.
