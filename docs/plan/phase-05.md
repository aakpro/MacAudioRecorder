# Phase 5: Clean text and languages (v1.12.0)

**Goal:** no tags, loops or invented credits in any output, the right language label, and a readable plain transcript. Applies to Whisper results only (the old Apple engine returns single words).

**Read:** `SpeechTranscriptionService.swift` (Whisper part and `exportCompanionArtifacts`), `TranscriptionResult.swift`.

All three types are pure: no I/O, no state. Put them in `Core/Transcription/`.

## 1. `TranscriptPostProcessor`

```swift
public enum TranscriptPostProcessor {
    public static func cleanText(_ text: String) -> String
    public static func process(_ segments: [TranscriptSegment]) -> [TranscriptSegment]
}
```

`cleanText`, in this order:
1. Remove `<|…|>`.
2. Remove annotations in `[…]` or `(…)`, ignoring case, when the content (spaces or `_` between words) is one of: inaudible, laughter, laughing, laughs, laughtering, music, music playing, applause, silence, blank audio, typing, ambient, ambient noise, pause, whistling, coughing, coughs, sighs, clears throat, noise, background noise, foreign language, speaking in foreign language, speaking in a foreign language, speaks foreign language, speaks in foreign language. Keep everything else in brackets, such as "(PR)" or "(v2)".
3. Remove `♪` and `>>`.
4. Remove one leading `- ` or `– `.
5. Collapse loops, comparing words in lower case without punctuation: one word repeated 4 or more times in a row, or a phrase of 2 to 4 words repeated 3 or more times in a row. Keep the first occurrence.
6. Collapse whitespace and trim.
7. If there is no upper-case letter and the first character is a lower-case letter, capitalize it.
8. If no letter or digit is left, return `""`.

`process`:
- Clean each segment. Drop it if empty, or if the whole segment is a known hallucination.
- Hallucinations, compared in lower case with everything except letters and digits turned into single spaces:
  - exactly: `thank you for watching`, `thanks for watching`, `thank you so much for watching`, `like and subscribe`, `vielen dank fürs zuschauen`, `amara org`
  - starting with: `please subscribe`, `subtitles by`, `captions by`, `untertitel im auftrag`, `untertitelung im auftrag`, `untertitelung des zdf`, `untertitel der amara org`, `untertitel von`, `sous titrage`, `sous titres`
- Repeats of the previous kept segment (same comparison): with 3 or more words, drop the repeat. With fewer words, keep at most 2 in a row (people do say "yes" twice).
- If the text changed, set `words = nil`. Keep id, times, confidence, language and `isGap` as they are (`isGap` arrives in phase 8).

## 2. `LanguageAnalyzer`

```swift
public struct LanguageShare: Equatable, Sendable { public let code: String; public let fraction: Double }
public enum LanguageAnalyzer {
    public static func annotate(_ segments: [TranscriptSegment]) -> [TranscriptSegment]
    public static func shares(_ segments: [TranscriptSegment]) -> [LanguageShare]
    public static func label(_ shares: [LanguageShare]) -> String
}
```
`annotate`, per segment:
1. More than half of the letters are Arabic script (U+0600–06FF, U+0750–077F, U+FB50–FDFF, U+FE70–FEFF): `fa`. `NLLanguageRecognizer` cannot do this, it returns nothing for Farsi.
2. Fewer than 3 words: undecided.
3. Otherwise `NLLanguageRecognizer` with `languageConstraints = [.english, .german]`; no result: undecided.
4. Undecided segments take the language of the segment before; leading ones take the first decided language.

`shares`: weighted by duration, largest first, ties by code, only segments with a language. `label`: empty gives `Unknown`; top share of at least 0.9 gives its name; otherwise every share of at least 0.05 as `English 72% · German 28%` (rounded). Names: en English, de German, fa Farsi, anything else the code in capitals.

## 3. `TranscriptFormatter`

```swift
public enum TranscriptFormatter { public static func plainText(_ segments: [TranscriptSegment]) -> String }
```
Paragraphs of segment texts joined by a space, separated by a blank line, ending with one newline. A new paragraph starts when the pause before a segment is at least 2 s, when the paragraph is already at least 60 s long, or when the language changes (both known). Each starts with `[HH:MM:SS] ` (whole seconds, cut). After a language change add `(DE) `, `(EN) ` or `(FA) `. No segments: `""`.

## 4. Wiring

- `transcribeWithWhisper`: `LanguageAnalyzer.annotate(TranscriptPostProcessor.process(mapped))`. `fullText` from the result. `detectedLanguages` = the codes of `shares`, in order. Delete every use of `res.language`.
- `exportCompanionArtifacts`: `_Transcript.txt` is `TranscriptFormatter.plainText(result.segments)`, or `fullText` if there are no segments. The notes' language line is `LanguageAnalyzer.label(shares)` when segments have languages, otherwise as today. Keep the prefix `**Language**: `.

## Own tests to add

Cleaning does not change times or ids. A transcript of only hallucinations becomes empty.

## Release notes: bullets

- Transcripts no longer contain tags such as [inaudible], repeated loops, or invented video credits.
- The notes show the real languages of the meeting.
- The plain transcript has paragraphs with times.

## Done when

`Scripts/check.sh 5` passes, the user says passed, v1.12.0 is a pre-release.
