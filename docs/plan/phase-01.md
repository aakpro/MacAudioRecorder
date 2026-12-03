# Phase 1: Recording and privacy safety (v1.8.0)

**Goal:** four promises the app makes today but does not keep.

| Today | After |
|---|---|
| Pause only changes the label. Audio is still written. | Paused audio is not in the file, and markers match the file. |
| After sleep the app stays "Paused" forever. | It resumes on wake, unless the user paused. |
| "Selected Apps Only" records the **whole Mac** when the app is not running or nothing is selected. | It refuses with a clear message. |
| If on-device recognition fails, audio may be sent to Apple. | Speech recognition only ever runs on this Mac. |

Pause and sleep must be fixed together: with a working pause, the old wake code would stop the recording for good.

**Read:** `ResilientAudioWriter.swift`, `RecordingManager.swift`, `AudioCaptureService.swift`, `SpeechTranscriptionService.swift` lines 235–470, `RecordingSettings.swift`, `SettingsView.swift`, `MenuBarContentView.swift` lines 85–100.

## 1. Pause in `ResilientAudioWriter`

This design was prototyped and measured (2.13 s in the file instead of 4.27 s, in all three formats). Add to `WriterState`: `isPaused`, `needsRebase`, `timeOffset: CMTime = .zero`, `lastSourceEnd: CMTime = .invalid`. Then:

```swift
public func pause() { state.withLock { $0.isPaused = true } }
public func resume() { state.withLock { if $0.isPaused { $0.isPaused = false; $0.needsRebase = true } } }
public var isPaused: Bool { state.withLock { $0.isPaused } }
```

In `append`, after the presentation time is validated and before the writer starts:
1. If paused: return `false`.
2. If `needsRebase`: clear it. If `lastSourceEnd` is valid and `presentationTime - lastSourceEnd > 0`, add that gap to `timeOffset`.
3. `outTime = presentationTime - timeOffset`. If `timeOffset` is not zero, append a copy made with `CMSampleBufferCreateCopyWithNewTiming`: read all entries with `CMSampleBufferGetSampleTimingInfoArray`, subtract `timeOffset` from each valid presentation and decode time, keep the durations.
4. Use `outTime` for `startSession`, `firstSampleTime` and `lastSampleTime`. After a successful append set `lastSourceEnd = presentationTime + sampleCount / sampleRate`. **Do not** use `CMSampleBufferGetDuration` (wrong for the test mock).

`recordedDuration` then leaves out pauses, so markers and the timer are right without further changes.

## 2. `Core/PauseCoordinator.swift` (new)

```swift
public enum PauseReason: Equatable, Sendable { case user, systemSleep }

public struct PauseCoordinator: Sendable {
    public enum WriterAction: Equatable, Sendable { case none, pause, resume }
    public struct Outcome: Equatable, Sendable {
        public let status: RecordingStatus
        public let writerAction: WriterAction
        public init(status: RecordingStatus, writerAction: WriterAction)
    }
    public private(set) var reason: PauseReason?
    public init()
    public mutating func reset()
    public mutating func userPaused(status: RecordingStatus) -> Outcome
    public mutating func userResumed(status: RecordingStatus) -> Outcome
    public mutating func systemWillSleep(status: RecordingStatus) -> Outcome
    public mutating func systemDidWake(status: RecordingStatus) -> Outcome
    public func statusAfterRecovery() -> RecordingStatus
}
```

| Call | Condition | Reason becomes | Outcome |
|---|---|---|---|
| `userPaused` | status is `.recording` | `.user` | `.paused`, pause |
| `userResumed` | status is `.paused` | nil | `.recording`, resume |
| `systemWillSleep` | status is `.recording` | `.systemSleep` | `.paused`, pause |
| `systemDidWake` | reason is `.systemSleep` (any status) | nil | `.paused` becomes `.recording`, other statuses stay; resume |
| any of these | otherwise | unchanged | status unchanged, none |
| `statusAfterRecovery` | | | `.recording` if reason is nil, else `.paused` |

## 3. `RecordingManager`

Replace `isPaused` with `private var pause = PauseCoordinator()`. Add `private func apply(_ outcome: PauseCoordinator.Outcome)`: set `status`; on `.pause` call `pause()` then `flush()` on all three writers (main, system stem, microphone stem); on `.resume` call `resume()` on all three. Use it in `pauseRecording`, `resumeRecording`, `systemWillSleep`, `systemDidWake`. In `audioCaptureDidEncounterError`, after a successful restart: `status = pause.statusAfterRecovery()`. Call `pause.reset()` in `startRecording` and at the end of `stopRecording`.

## 4. Selected apps in `AudioCaptureService`

```swift
public enum CaptureTargets: Equatable, Sendable { case wholeSystem, apps([String]), noneRunning }
public enum AudioCaptureError: LocalizedError, Equatable { case noTargetAppRunning }
public static func resolveTargets(mode: CaptureTargetMode, selected: [String], running: [String]) -> CaptureTargets
```
`.allSystem` gives `.wholeSystem`. `.specificApps` gives the selected IDs that are running, in the selected order, or `.noneRunning`. `startCapture` gets `targetMode: CaptureTargetMode = .allSystem` before `targetAppBundleIDs`; both call sites in `RecordingManager` (start and recovery) pass `settings.targetMode` and `settings.targetAppBundleIDs`. On `.noneRunning` throw `AudioCaptureError.noTargetAppRunning` (call it as `Self.resolveTargets(…)`, `check.sh` looks for that), with the text "None of the selected apps is running. Start one of them, or set Capture Scope to All System Audio." If `startCapture` throws anywhere, clear the three stored callbacks.

## 5. Speech stays on this Mac

- `performSingleRecognition`: drop the `requireOnDevice` parameter and set `request.requiresOnDeviceRecognition = true`.
- `executeRecognitionTask`: if `!recognizer.supportsOnDeviceRecognition`, throw the new `TranscriptionError.onDeviceRecognitionUnavailable(String)`. Delete the retry without it.
- Remove `preferOnDevice` from all signatures, `preferOnDeviceRecognition` from `RecordingSettings`, and its toggle and caption from `SettingsView`.

## 6. Be honest on macOS 14

`public static var supportsMicrophoneCapture: Bool` on `AudioCaptureService` (true on macOS 15+). Where it is false, disable both "my voice" toggles (menu and settings) and show "Recording your voice needs macOS 15 or later."

## Own tests to add

`RecordingSessionTests`: settings encode and decode without `preferOnDeviceRecognition`. That is all; the acceptance tests cover the rest.

## Don't

Touch Whisper, subtitles or notes.

## User looks at once

Record 10 s, pause 10 s, resume 10 s, stop: the file is about 20 s. Choose "Selected Apps Only" with no app selected and press Start: an error appears and nothing is recorded.

## Release notes: bullets

- Pause now really pauses: paused audio is no longer in the file.
- Recording continues after the Mac wakes from sleep.
- "Selected Apps Only" never records the whole Mac by mistake.
- Speech recognition never sends audio to Apple's servers.

## Done when

`Scripts/check.sh 1` passes, the user says passed, v1.8.0 is a pre-release. Then **STOP for audit 1**.
