# Final audit (Phases 0–10)

Date: 2026-12-03. Main at b5a3e00, PRs #2–#12, releases v1.7.2–v1.17.0. Result: **2 findings to fix**, everything else passed.

I ran no tests and changed nothing in the repo. I only read code, `.verify/` records (summary lines and hashes, not the logs) and GitHub data. I downloaded the 11 release zips into the scratchpad and deleted them afterwards.

## Findings to fix

1. **Phase 10: errors from Apple's notes model on macOS 27 are not mapped.** `AppleNotesModel.mapError` (`Sources/InternalSoundRecorderCore/Core/Notes/AppleNotesModel.swift:138`) only handles `LanguageModelSession.GenerationError`. `phase-10.md` §5 also asks for `LanguageModelError` on macOS 27+. The 27.2 SDK marks `GenerationError` as deprecated in 27.0 and points to `LanguageModelError.contextSizeExceeded` and `SystemLanguageModel.Error.assetsUnavailable` instead. On macOS 27, which this Mac runs:
   - A chunk that is too large for the context ends up as `.failed`, so it is skipped and listed under "Not summarized" instead of being split in half.
   - Missing model assets skip every chunk, and the notes say "The model could not summarize this meeting." instead of the real reason.

   Fix: inside `if #available(macOS 27.0, *)`, map these errors:
   - `LanguageModelError.contextSizeExceeded` to `contextTooLarge`;
   - guardrail, refusal and unsupported language or locale to `refused`;
   - `SystemLanguageModel.Error.assetsUnavailable` to `unavailable`.

   Keep the `GenerationError` mapping for macOS 26. This needs no new test, because the fakes already cover `NotesModelError`.
2. **Phase 8: `TranscribeEval` does not print "gaps recovered".** `phase-08.md` §5 asks for coverage, gaps left **and gaps recovered**. `Sources/TranscribeEval/main.swift:89` prints only `coverage` and `gaps`. `CoverageGuard` computes `recoveredGaps`, but `transcribeWithWhisper` drops it (`SpeechTranscriptionService.swift:110` keeps only `report.coverage`). PR #10 does not mention this as a deviation. Fix: carry `recoveredGaps` in `TranscriptionResult`, as an optional last init parameter, and print it.

## 1. Plan, scripts and tests unchanged: passed
- The SHA-256 of `docs/plan/SHA256SUMS` is `21f02f30…55a9`, the same as at handover. `shasum -c` reports all 33 plan files OK.
- `check.sh`, `verify.sh`, `verify_app.sh`, `merge.sh`, `release.sh` and the three `Scripts/eval/` files are byte-identical to the plan.
- `bundle_app.sh` differs by exactly the one `platform_version` line from `phase-09.md` §6, added in PR #11.
- All 11 acceptance files (P00–P10) are byte-identical to the plan.
- The test count went from 30 to 127 functions. Four tests were removed: `testWhisperKitInitialization`, `testEnforceSingleInstanceExecution`, `testWordLevelSegmentsAggregatedIntoSmartSubtitles` and `testSpeechTranscriptionServiceInitializationAndLocales`. All four are on the allowlist in `check.sh`.
- Every test function contains an assertion, and no test is skipped or disabled.

## 2. New types are used by the app: passed
Each listed type has a call site in app code, not only in tests:
- `SubtitleBuilder`: `TranscriptionResult.srtFormat`.
- `TranscriptPostProcessor`: the Whisper path, the guard and the Apple engine (as `phase-09.md` §3 asks).
- `LanguageAnalyzer` and `TranscriptFormatter`: the service, the notes and `RecordingManager`.
- `SettingsStore` and `WhisperModelManager`: owned by `RecordingManager`.
- `CoverageGuard` and `AudioActivityAnalyzer`: `transcribeWithWhisper`.
- `EngineSelector`, `EngineRunner` and `AppleSpeechEngine`: `transcribe` and `SettingsView`.
- `MeetingNotesGenerator`, `NotesRenderer` and `AppleNotesModel`: the second step in `RecordingManager`.

Checks from my own list that also held:
- `TranscribeEval` prints no transcript text and calls `transcribeWithWhisper` and `AppleSpeechEngine` directly, without fallback.
- There is one `AVAudioConverter`, rebuilt only when the rate changes. Stem handlers are `nil` without stems, at both start and recovery.
- Every settings key decodes on its own (`try?` per key). `recordedAt` is captured before the task starts.
- An `.installed` marker is written only after the download finishes. Delete only removes the Application Support folder. Late progress is ignored. The real turbo folder matches `installedFolder`.
- Audio is read in chunks of 10 s at most. Each gap is tried once.
- `CancellationError` is rethrown. The Apple collector is cancelled and the analyzer finished on any error.
- The transcript is saved before the notes are written, and each call opens a new `LanguageModelSession`. Owners and times are checked against their chunk.

## 3. Verification and releases: passed
- PRs #2–#12 are all merged, and each PR head is its verified commit.
- Each verified commit has a `.verify/<sha>.txt` record that says PASSED, with 30, 43, 49, 58, 70, 82, 88, 98, 108, 117 and 127 tests in phase order. Each log hash matches its record.
- The failed first run of phase 4 (`677085f`, 2 failures) was fixed in `2236dbc`, and only that commit was merged.
- Each tag `v1.7.2`–`v1.17.0` points at its merge commit, and each tag's tree is identical to its verified commit.
- Each phase commit comes after the previous release.
- All 11 releases are pre-releases with one zip each. Each asset digest equals the SHA-256 in its release notes.
- Every binary is `x86_64 arm64`, with `minos 14.0` on both slices, `LSMinimumSystemVersion` 14.0 and the right version.
- v1.16.0 and v1.17.0 are built with SDK 27.2. `Speech` and `FoundationModels` are linked weakly on both architectures. Compared with v1.15.0, nothing else is linked differently.
- v1.7.1 is still Latest.

## 4. Nothing private: passed
- `docs/` and `.verify/` appear in no commit on any branch. No audio, `.srt`, transcript, notes, marker or JSON files were ever added.
- At b5a3e00, no tracked file contains `/Users/…`, the user's name or an email address.
- The bodies and comments of PRs #2–#12, and the release notes, contain no personal paths or names.
- A `strings` scan of all 11 binaries found nothing personal.

## 5. Eval numbers and promises: passed, apart from findings 1 and 2
The eval tables in the PR comments were run on the verified commits (`344fe8c`, `d3f2347`, `01010e1` and `e8607c5`), and they meet the limits:
- **#4, base:** en 0, de 0, en_far 0 (limit 2), mix 11 (limit 14), mix_far 17 (limit 21).
- **#9, turbo:** en, de and en_far 0; mix 9 against base's 11; 0 overlaps and 0 long lines in both tables. mix_far tied base at 16/46, with a lower WER (41.3% against 57.7%). This is the documented deviation.
- **#10:** no row rose; mix_far improved to 14/46. en and de are still 0.
- **#11, Apple:** en 0, de 0, en_far 0.

Each PR's files match its phase.

## Notes, not findings
- PRs #6 and #9 say "Deviations: none", although STATE.md records a deviation for each. #6 mentions it only in a comment, and #9 only in its eval note.
- In both cases the plan said to STOP:
  - Phase 4: rule 5 says to stop if an acceptance test looks wrong.
  - Phase 7: `phase-07.md` says to stop if turbo is not better on mix_far.

  Gemini went on instead. PR #9 was merged 3 seconds after its eval table was posted. You've accepted both, so I'm only recording this.
- After a delete, the legacy base model in `~/Documents` is still detected as installed. This is read-only and intended.
- `STATE.md` still says "Final audit: not done". Gemini owns that file.

## Re-check of the two findings (2026-12-03, main at bbfd8f7)
Both findings are fixed in PR #13 (`9032885`, merged as `bbfd8f7`) and release v1.17.1. Result: **passed**.
- **Finding 1:** `mapError` now handles errors inside `if #available(macOS 27.0, *)`. It maps `LanguageModelError.contextSizeExceeded` to `contextTooLarge`, maps guardrail, refusal and unsupported language or locale to `refused`, and maps `SystemLanguageModel.Error.assetsUnavailable` to `unavailable`. The case names match the 27.2 SDK. The `GenerationError` mapping for macOS 26 is kept. Both catch sites go through `mapError`. `MeetingNotesGenerator` splits on `contextTooLarge` and returns the real `unavailable` reason.
- **Finding 2:** `TranscriptionResult` has `recoveredGaps: Int? = nil` as its last init parameter. `transcribeWithWhisper` sets it from `CoverageGuard`, and `TranscribeEval` prints `recovered=`. A nil value prints as 0, the same way `coverage` already does. One new test was added.
- **Plan:** the SHA-256 is unchanged and `shasum -c` reports all files OK. The commit changes no scripts, acceptance files, `docs/` or `.verify/`.
- **Verification:** `.verify/9032885….txt` says PASSED with 128 tests, and its log hash matches. The PR head is the verified commit.
- **Release:** the tag `v1.17.1` points to the merge commit `bbfd8f7`, and its tree is identical to `9032885`. v1.17.1 is a pre-release with one zip. The zip's SHA-256 (`ba09efd5…a034`) equals the release notes and the asset digest.
- **Binary:** `x86_64 arm64`, with `minos 14.0` on both slices and SDK 27.2. Info.plist has version 1.17.1 and minimum 14.0. `Speech` and `FoundationModels` are linked weakly, and linking is otherwise identical to v1.17.0. The `LanguageModelError` symbols are weak references. The binary is ad-hoc signed, and a strings scan found nothing personal.
- v1.7.1 is still Latest. The next step, on the user's word, is to promote **v1.17.1** (not v1.17.0) to Latest.
