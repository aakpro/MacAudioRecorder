# Phase 8: Coverage guard (v1.15.0)

**Goal:** speech is never lost silently again. Find audible parts without text, try them once more, and mark what is still missing.

**Read:** `SpeechTranscriptionService.swift` (Whisper part), `TranscriptionResult.swift`, `SubtitleBuilder.swift`, `TranscriptFormatter.swift`, `LanguageAnalyzer.swift`, `Sources/TranscribeEval/main.swift`.

## 1. `Core/Analysis/AudioActivityAnalyzer.swift` (new)

```swift
public struct AudioActivity: Equatable, Sendable {
    public let frameDuration: Double
    public let active: [Bool]
    public let noiseFloor: Float
    public var duration: Double        // frames × frameDuration
    public var activeSeconds: Double   // active frames × frameDuration
}
public enum AudioActivityAnalyzer {
    public static func analyze(url: URL, frameDuration: Double = 0.5) throws -> AudioActivity
    public static func activity(levels: [Float], frameDuration: Double) -> AudioActivity
}
```
- `levels` are RMS values in dBFS, one per frame. `noiseFloor = min(10th percentile, -40)` (sorted, index `count / 10`). A frame is active when it is above `noiseFloor + 10` **and** above −65.
- `analyze` reads with `AVAudioFile` in chunks of at most 10 s (never the whole file), averages the channels, and treats digital silence as −120 dBFS.

## 2. `TranscriptCoverage` (new)

```swift
public struct CoverageReport: Equatable, Sendable { public let coverage: Double; public let gaps: [ClosedRange<Double>] }
public enum TranscriptCoverage {
    public static func report(activity: AudioActivity, segments: [TranscriptSegment]) -> CoverageReport
}
```
- Covered time: for a segment with words, each word's time ± 0.5 s; without words, the whole segment. Segments with `isGap == true` or empty text cover nothing. A frame is covered when its middle is.
- `coverage` = covered active frames ÷ active frames (1 when nothing is active).
- Gaps: runs of uncovered frames, cut to their first and last active frame, at least 8 s long, at least half active.

## 3. `CoverageGuard` (new)

```swift
public protocol SpanTranscribing: Sendable { func transcribe(start: Double, end: Double) async throws -> [TranscriptSegment] }
public struct GuardedTranscript: Sendable { public let segments: [TranscriptSegment]; public let report: CoverageReport; public let recoveredGaps: Int }
public enum CoverageGuard {
    public static func fill(segments: [TranscriptSegment], activity: AudioActivity, using transcriber: any SpanTranscribing) async -> GuardedTranscript
}
```
For each gap: transcribe from `max(0, start − 2)` to `min(duration, end + 2)`; times in the answer are already absolute. Clean the answer with `TranscriptPostProcessor`, keep only segments whose middle lies inside the gap. Something left: merge it, `recoveredGaps += 1`. Nothing left, or an error: add a placeholder (`isGap = true`, empty text, the gap's times). Each gap is tried once. Sort by time. The report is computed again at the end.

`TranscriptSegment` gets `public var isGap: Bool?` (last init parameter, default `nil`).

## 4. Placeholders

- `TranscriptFormatter`: own paragraph `⚠️ [MM:SS–MM:SS — speech not transcribed]` (hours when needed).
- `markdownMeetingNotes`: the same line inside its blocks.
- `SubtitleBuilder` skips them. `LanguageAnalyzer` gives them no language and does not count them. `TranscriptPostProcessor` keeps them.

## 5. Wiring

- `WhisperSpanTranscriber`: `AudioProcessor.loadAudioAsFloatArray(fromPath:startTime:endTime:)`, then `transcribe(audioArray:decodeOptions:)` with the same `WhisperDecoding` options, `mapSegments`, add `start` to segment **and** word times.
- `transcribeWithWhisper`: run the analysis at the same time as the transcription. Order: map, clean, guard, annotate languages. If the analysis fails, skip the guard and leave `coverage` nil.
- `TranscriptionResult` gets `coverage: Double? = nil`. Notes: `**Speech transcribed**: 93%` after the engine line.
- `TranscribeEval` also prints coverage in percent, gaps left and gaps recovered.

## Step E also asks for

> Please also run `make eval MODEL=openai_whisper-large-v3-v20240930_turbo` and paste the output.

Lost sentences may not rise by more than 1 in any row compared with phase 7, and en and de stay 0.

## Own tests to add

Word times of recovered segments are shifted too (through a fake). Placeholders survive `TranscriptPostProcessor` and have no language.

## Release notes: bullets

- The app checks every transcript against the audio and tries missing parts again.
- Anything still missing is marked in the notes and transcript, and the notes show how much speech was transcribed.

## Done when

`Scripts/check.sh 8` passes, the user says passed, the table is in the PR, v1.15.0 is a pre-release.
