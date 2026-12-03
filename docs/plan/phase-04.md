# Phase 4: Subtitles (v1.11.0)

**Goal:** subtitles in the right word order, never overlapping, never cut off, readable. Built once, from word times.

**Read:** `TranscriptionResult.swift`, `TranscriptionTests.swift`.

## 1. `Core/Subtitles/SubtitleBuilder.swift` (new)

```swift
public struct SubtitleCard: Equatable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval
    public let lines: [String]
    public var text: String { lines.joined(separator: " ") }
}
public enum SubtitleBuilder {
    public static func build(_ segments: [TranscriptSegment]) -> [SubtitleCard]
    public static func wrap(_ text: String, maxLineLength: Int = 42) -> [String]?
    public static func srt(_ cards: [SubtitleCard]) -> String
    public static func timestamp(_ time: TimeInterval) -> String
}
```

**Tokens.** Go through the segments by `timestamp` (stable order).
- With `words`: a word that starts with whitespace, or the first of its segment, starts a token. Any other word is glued to the token before it ("follow" + "-up"). Trim tokens, drop empty ones.
- Without `words`: split the text at whitespace and spread the time over the parts in proportion to `part.count + 1`. The last part ends exactly at the segment's end.
- Make times sane: `start` never before the previous token's `start`, `end` never before `start`.

**Cards.** Add tokens to the current card. Before adding token `t` to a non-empty card, start a new card if any of these is true:
1. `t.start − last.end >= 0.5`
2. `wrap(text + " " + t.text)` is `nil`
3. `t.end − first.start > 7.0`
4. the card has at least 15 characters and its last token ends a sentence (last character, ignoring closing quotes and brackets, is one of `. ? ! … ؟`)

A single token longer than 42 characters is a card of its own, on one line. This is the only exception to the line limit.

**Times**, in order:
- `start = max(first.start, previous.end + 0.08)` (first card: `first.start`)
- `wanted = min(max(last.end, start + 1.0, start + characters / 20), start + 7.0)`
- `limit = next card's first.start − 0.08` (none for the last card)
- `end = min(wanted, max(limit, start + 0.3))`

**`wrap`.** Up to 42 characters: one line. Otherwise try every gap between words, keep those where both lines have at most 42 characters, take the one with the smallest length difference (first one wins a tie). None: `nil`. Words are never reordered.

**`timestamp`.** `HH:MM:SS,mmm` from `Int((max(0, time) × 1000).rounded())`. Round, do not cut.

**`srt`.** Numbered from 1, one blank line after each card. No cards: `""`.

## 2. `Core/Subtitles/SRTLinter.swift` (new)

```swift
public enum SRTLinter {
    public enum Issue: Equatable, Sendable {
        case overlap(Int), lineTooLong(Int), tooManyLines(Int), empty(Int), tooShort(Int), tooLong(Int), fastReading(Int)
    }
    public static func lint(_ cards: [SubtitleCard]) -> [Issue]
    public static func parse(_ srt: String) -> [SubtitleCard]
}
```
Numbers are 1-based card numbers; `overlap` names the earlier card. `lineTooLong`: more than 42 characters and more than one word. `tooManyLines`: more than 2. `tooShort`: under 0.299 s. `tooLong`: over 7.001 s. `fastReading`: over 20 characters per second (a warning, not an error).

## 3. `TranscriptionResult`

`srtFormat` becomes `SubtitleBuilder.srt(SubtitleBuilder.build(segments))`. Without segments it is empty, even if there is text. `markdownMeetingNotes` groups `segments` into its 45 s blocks directly. Delete `aggregatedPhrases`, `wrapSubtitleText` and `formatSRTTime`.

## Tests

Delete `testWordLevelSegmentsAggregatedIntoSmartSubtitles` (the acceptance tests contain it). `testTranscriptionResultSRTFormatting` must pass unchanged. Add: a right-to-left card keeps its word order; a 60-character single word becomes one card.

## Don't

Change transcription or text cleanup.

## Release notes: bullets

- Subtitle words are never reordered or cut off.
- Subtitles no longer overlap, have at most two lines of 42 characters, and follow the spoken words.

## Done when

`Scripts/check.sh 4` passes, the user says passed, v1.11.0 is a pre-release.
