# Phase 10: Meeting notes on macOS 26+ (v1.17.0)

**Goal:** real notes (summary, decisions, action items, open questions, topics), written on this Mac by Apple's model. Nothing invented, nothing hidden. Where the model is not available, the notes say why and keep the transcript.

**Read:** `TranscriptionResult.swift`, `SpeechTranscriptionService.swift` (`exportCompanionArtifacts`), `RecordingManager.swift` (transcription task), `TranscriptFormatter.swift`, `MenuBarContentView.swift` (status badge), `SettingsView.swift`.

## 1. `Core/Notes/NotesTypes.swift` (new)

```swift
public struct NotesActionItem: Equatable, Sendable { public var task: String; public var owner: String?; public var timestamp: TimeInterval? }
public struct NotesTopic: Equatable, Sendable { public var title: String; public var timestamp: TimeInterval }
public struct ChunkNotes: Equatable, Sendable { summary, decisions: [String]; actionItems: [NotesActionItem]; openQuestions: [String]; topics: [NotesTopic] }
public struct MeetingNotes: Equatable, Sendable { … the same … ; public var skippedRanges: [ClosedRange<TimeInterval>] }
public enum NotesModelError: Error, Equatable { case contextTooLarge, refused, unavailable(String), failed(String) }
public protocol NotesModel: Sendable {
    var maxChunkCharacters: Int { get }
    func summarize(chunk: String, languageCode: String) async throws -> ChunkNotes
    func condense(_ bullets: [String], to maximum: Int, languageCode: String) async throws -> [String]
}
public enum NotesOutcome: Equatable, Sendable { case notes(MeetingNotes), unavailable(reason: String) }
public struct NotesHeader: Sendable { init(recordingName:recordedAt:duration:languages:engine:coverage:) }
```
All structs have public memberwise inits in this order (see the acceptance tests).

## 2. `NotesChunker` (new, pure)

`static func chunks(_ segments: [TranscriptSegment], markers: [MarkerItem], maxCharacters: Int) -> [NotesChunk]` with `NotesChunk { text: String, range: ClosedRange<TimeInterval> }`.
- One line per segment: `[MM:SS] text` (`[HH:MM:SS]` from one hour). Skip gap placeholders.
- Never longer than `maxCharacters`. A single longer line is split at spaces, each part with its own time (proportional). The last line of a chunk is repeated at the start of the next one only if it fits.
- A marker appears exactly once, as `[MM:SS] MARKER: label`, in the first chunk whose range contains it, else in the nearest chunk. Its characters count.

## 3. `MeetingNotesGenerator` (new)

`init(model: any NotesModel)`, `func generate(segments:markers:languageCode:) async -> NotesOutcome`.
1. No text: `.unavailable(reason: "No speech was transcribed.")`.
2. Summarize the chunks one after the other.
   - `contextTooLarge`: split the chunk's lines in half and try both, up to 3 levels deep, then skip it.
   - `unavailable(reason)`: stop, return `.unavailable(reason:)`.
   - `refused`, `failed`, any other error: add the chunk's range to `skippedRanges` and go on.
   - Every chunk skipped: `.unavailable(reason: "The model could not summarize this meeting.")`.
3. **Check every answer against its chunk:** an owner stays only if the name appears in the chunk text (ignoring case); empty becomes `nil`. A time outside the chunk's range becomes `nil` for action items; topics with such a time are dropped. Trim texts, drop empty ones.
4. Merge in order and drop duplicates (compare in lower case without punctuation). More than 8 summary bullets: `condense(to: 8)`; if that fails, keep the first 2 bullets of each chunk, at most 12.

## 4. `NotesRenderer` (new, pure)

`static func markdown(header:outcome:segments:markers:) -> String`, in this order; leave out empty sections:
```
# Meeting Notes — <recordingName>
**Date**: … (RecordingNaming.displayDate)   **Duration**: 61m 1s   **Languages**: …   **Engine**: …   **Speech transcribed**: 97%     (one per line)
## Summary        - bullet
## Decisions      - bullet
## Action items   - [ ] task — owner [MM:SS]      (owner and time only if known)
## Open questions - bullet
## Topics         - [MM:SS] title
## Markers        - **[MM:SS]** label
Not summarized: [MM:SS–MM:SS], …                  (only if something was skipped)
<details><summary>Full transcript</summary> … TranscriptFormatter.plainText … </details>
```
`.unavailable`: `No AI summary: <reason>` instead of the AI sections; markers and transcript stay.

## 5. `AppleNotesModel` (new, `#if canImport(FoundationModels)`, `@available(macOS 26.0, *)`)

- `init?`-style factory returning a reason when not possible: `SystemLanguageModel.default.availability` must be `.available`, and `supportsLocale(Locale(identifier: languageCode))` must be true (it is false for Farsi). Reasons are plain English, for example "Apple Intelligence is turned off." or "Apple's model does not support Farsi."
- `maxChunkCharacters = max(2_000, Int(Double(SystemLanguageModel.default.contextSize - 1_500) * 2.5))`.
- A **fresh** `LanguageModelSession(instructions:)` for every call, `respond(to:generating:options:)` with temperature 0.2 and `@Generable` types (times as `"MM:SS"` text, parsed afterwards).
- Instructions: "You write meeting notes from a transcript. Use only what the transcript says. Never invent names, owners, dates or numbers. Leave a list empty when the transcript has nothing for it. Do not try to fill lists. Give the time of the line you used. Write in <language>. Keep technical terms as spoken."
- Errors: on macOS 27+ `LanguageModelError`, on 26 `LanguageModelSession.GenerationError` (deprecated later, both compile). Map `contextSizeExceeded` / `exceededContextWindowSize` to `contextTooLarge`; guardrail, refusal and unsupported language to `refused`; assets unavailable to `unavailable`; the rest to `failed(localizedDescription)`.

## 6. Wiring

- New setting `writeAINotes: Bool = true`, a toggle "Write a summary with Apple Intelligence (macOS 26+)", disabled below 26.
- `RecordingManager`: first save subtitles, transcript and today's notes, exactly as now. **Then**, as a second step with `@Published isWritingNotes` ("WRITING NOTES…" badge), generate and overwrite `_Notes.md`. Saving the transcript never depends on it. Below 26, or with the setting off, the reason is "Needs macOS 26 or later." or "Turned off in Settings.".
- Language of the notes: the meeting's largest language share. Markers come from the recording.
- `markdownMeetingNotes` stays as the immediate first version.

## Step E also asks for

> Please also record or play a short English meeting and check the notes: no invented names, the times make sense, and the transcript is complete.

## Own tests to add

Duplicate action items are merged. Markers outside the transcript appear once.

## Release notes: bullets

- On macOS 26 and later the notes contain a real summary, decisions, action items, open questions and topics, written on this Mac.
- Names and times are checked against the transcript. Parts that could not be summarized are listed.
- Without Apple Intelligence, or in Farsi, the notes say why there is no summary.

## Done when

`Scripts/check.sh 10` passes, the user says passed and has looked at one meeting, v1.17.0 is a pre-release. Then **STOP for the final audit**. Do not promote anything to Latest.
