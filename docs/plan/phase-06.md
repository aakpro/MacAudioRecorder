# Phase 6: Settings, dates and file names (v1.13.0)

**Goal:** settings survive a relaunch, language choices are honest, and dates and names show when the recording started, in local time.

**Read:** `RecordingSettings.swift`, `RecordingManager.swift`, `SettingsView.swift`, `SpeechTranscriptionService.swift`, `TranscriptionResult.swift` (notes header).

## 1. `Models/TranscriptionLanguage.swift` (new)

```swift
public enum TranscriptionLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto, english = "en", german = "de", farsi = "fa"
    public var whisperCode: String?      // nil for auto, otherwise the raw value
    public var displayName: String       // "Auto (English, German, Farsi)", "English", "German", "Farsi"
}
```

## 2. `RecordingSettings`

- Add `language: TranscriptionLanguage = .auto` and `modelChosenByUser: Bool = false`. Conform to `Equatable`.
- Remove `transcriptionPrimaryLocale` and `transcriptionSecondaryLocale`.
- Write `init(from:)` by hand: every key is read on its own and falls back to its default when it is missing, unknown or invalid. One bad value must never reset the others.

## 3. `Core/SettingsStore.swift` (new)

```swift
public final class SettingsStore: @unchecked Sendable {
    public static let defaultKey = "com.internalsoundrecorder.settings"
    public init(defaults: UserDefaults = .standard, key: String = SettingsStore.defaultKey)
    public func load() -> RecordingSettings      // missing or unreadable data gives .default
    public func save(_ settings: RecordingSettings)
}
```
`RecordingManager.init(settingsStore: SettingsStore = SettingsStore())` loads the settings; `settings` gets a `didSet` that saves them.

## 4. Language settings

- `SettingsView`: one picker over `TranscriptionLanguage.allCases`. For anything but Auto show: "Speech in other languages will be translated or skipped." Remove the second-language picker and the Persian notice. If the engine is Apple and the language is Farsi, show: "Apple Speech does not support Farsi. Use Whisper."
- The model picker sets `modelChosenByUser = true` when the user changes it.
- `SpeechTranscriptionService.transcribe` takes `language: TranscriptionLanguage` instead of the two locale parameters. Whisper gets `language.whisperCode`. The old Apple engine gets "en-US" for English, "de-DE" for German, the resolved system locale for Auto, and throws `unsupportedLanguage("Farsi")` for Farsi. Delete the second recognition pass, `supportedLanguages`, `SupportedLanguage` and `isPersianOrUnsupportedLocale`.

## 5. `Core/RecordingNaming.swift` (new)

```swift
public enum RecordingNaming {
    public static func baseName(start: Date, timeZone: TimeZone = .current) -> String     // SystemRecording_2026-11-30_14-02-11
    public static func displayDate(_ date: Date, timeZone: TimeZone = .current) -> String // 2026-11-30 14:02 (UTC+01:00)
}
```
`DateFormatter` with locale `en_US_POSIX` and the Gregorian calendar; formats `yyyy-MM-dd_HH-mm-ss` and `yyyy-MM-dd HH:mm '(UTC'xxx')'`.

- `startRecording` takes one `let start = Date()` and uses it for the name and for `recordingStartTime`. Existing files are never renamed.
- `exportCompanionArtifacts` and `markdownMeetingNotes` get `recordedAt: Date? = nil` as the last parameter. The notes show `**Date**: ` with `displayDate`, and no date line when it is `nil`. `RecordingManager` passes `recordingStartTime` (capture it before the task starts).
- `markers.txt`: the date line uses `displayDate(recordingStartTime)`.

## Tests

Delete `testSpeechTranscriptionServiceInitializationAndLocales`. Add: a fresh store next to an existing `recent_recordings` value leaves that value alone.

## User looks at once

Change language, quality and save folder, quit, open again: the choices are still there.

## Release notes: bullets

- Settings are remembered after a relaunch.
- Language choice: Auto, English, German or Farsi.
- Notes and file names use the local time at which the recording started.

## Done when

`Scripts/check.sh 6` passes, the user says passed, v1.13.0 is a pre-release.
