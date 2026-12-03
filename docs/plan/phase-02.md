# Phase 2: Stop losing speech (v1.9.0)

**Goal:** remove the cause of the ~30 s holes, keep the data later phases need, and add a tool that measures quality with numbers only.

**Read:** `SpeechTranscriptionService.swift` lines 138–271, `TranscriptionResult.swift` lines 1–67, `Package.swift`, `Makefile`.

## 1. `Core/Transcription/WhisperDecoding.swift` (new)

```swift
public enum WhisperDecoding {
    public static func makeOptions(language: String?) -> DecodingOptions
    public static func mapSegments(_ segments: [TranscriptionSegment]) -> [TranscriptSegment]
    public static func confidence(fromAvgLogprob value: Float) -> Float
}
```

`makeOptions`:
```swift
var o = DecodingOptions()
// nil, "" and "auto": o.detectLanguage = true. Otherwise: o.language = the part before "-" ("de-DE" becomes "de").
o.skipSpecialTokens = true
o.wordTimestamps = true
o.temperatureFallbackCount = 5
o.logProbThreshold = -1.0
o.compressionRatioThreshold = 2.4
o.firstTokenLogProbThreshold = nil   // The default of -1.5 drops whole 30 s windows.
return o
```
Nothing else. No prompt tokens and no chunking strategy: both were measured and made results worse.

`mapSegments`: remove `<|…|>` from the text and trim it; drop empty segments; `timestamp = start`; `duration = max(0.1, end - start)`; `confidence = confidence(fromAvgLogprob: avgLogprob)`; `languageCode = nil`; `words` mapped one to one. Word text keeps its **leading space** (it marks a new word). Remove `<|…|>` there too and drop words that are then empty. `nil` or empty words give `nil`.

`confidence`: `exp(value)` clamped to 0…1.

## 2. `TranscriptionResult.swift`

```swift
public struct TranscriptWord: Codable, Sendable, Equatable {
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var probability: Float
    public init(text: String, start: TimeInterval, end: TimeInterval, probability: Float)
}
```
`TranscriptSegment` gets `public var words: [TranscriptWord]?`, as the last init parameter with default `nil`.

## 3. `SpeechTranscriptionService.transcribeWithWhisper`

Use `WhisperDecoding.makeOptions(language: targetLanguage)`. Build the segments with `mapSegments(results.flatMap(\.segments))`. `fullText` is the segment texts joined with a space. **Delete the rule that forces Farsi** when the system locale is Persian or unsupported (keep `isPersianOrUnsupportedLocale`, the settings screen still uses it). Leave `detectedLanguages` as it is; phase 5 replaces it.

## 4. Measuring tool

- `Package.swift`: `.executableTarget(name: "TranscribeEval", dependencies: ["InternalSoundRecorderCore"])`. It is not part of the app bundle.
- `Sources/TranscribeEval/main.swift`, at most 80 lines. Arguments: `--model <id>` (default `openai_whisper-base`), `--out <folder>` (required), `--language <code>` (default `auto`), then files. For each file call `transcribeWithWhisper` **directly** (no engine fallback), write `<name>.json` as `[{"start":…,"end":…,"text":…}]` and `<name>.srt` with `result.srtFormat` into the output folder, and print one line: name, number of segments, seconds taken. It must never print transcript text. Exit with an error if a file fails.
- Copy `docs/plan/eval/gen_speech.py`, `score.py` and `run.sh` unchanged to `Scripts/eval/`.
- `Makefile`: 
  ```make
  MODEL ?= openai_whisper-base
  eval:
  	@./Scripts/eval/run.sh $(MODEL) $(FILES)
  ```

## Own tests to add

None beyond the acceptance tests. Do not test real Whisper.

## Step E also asks for

> Please also run `make eval` and paste the table (numbers only).

Expected with base (measured twice: 0, 0, 0, 11 and 17–18 lost; before the fix 0, 0, 1–7, 14–19 and 19–20):

| File | Lost sentences |
|---|---|
| en, de | 0 |
| en_far | at most 2 |
| mix | at most 14 of 46 |
| mix_far | at most 21 of 46 |

`de_far` is for information only: base cannot do it. Overlaps and long lines are still bad until phase 4. If a limit is missed, ask the user to run it once more (results vary a little). If it is missed twice, STOP.

## Don't

Change the model, the subtitles or the fallback engine. Do not download models yourself.

## Release notes: bullets

- Fixed the main cause of missing speech: whole 30-second parts are no longer dropped.
- A Persian system language no longer forces every meeting to be transcribed as Farsi.

## Done when

`Scripts/check.sh 2` passes, the user says passed, the table is within the limits and pasted into the PR, v1.9.0 is a pre-release.
