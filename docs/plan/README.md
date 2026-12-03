# Implementation plan: MacAudioRecorder transcription overhaul

| Role | Who |
|---|---|
| Executor | Gemini Hydrogen, in Antigravity, on this Mac |
| Test runner | The user |
| Auditor | Claude |

Start commit: `d1725bf` (v1.7.1). Repo: `aakpro/MacAudioRecorder`, **public**.
Read this file at the start of every phase, then only the file of that phase (`phase-NN.md`).

## 1. Hard rules

1. **Never run tests.** Not `swift test`, `make test`, `make verify`, `make eval`, `xcodebuild test`, and no single test either. Only the user runs them. You write tests and compile them (`Scripts/check.sh` does that).
2. **Never run the app.** No `make run`, no `open …app`, no `pkill` or `kill`, nothing in `/Applications`. The user may be recording a meeting.
3. **Never open private data.** Do not list, read, search or upload `~/Music/InternalSoundRecordings`, `MacAudioRecorder Transcription Report/`, `~/Library/Caches/InternalSoundRecorderEval` or `.verify/*.log`. You never need them.
4. **Git.** Stage files by name: `git add <path> …`. Never `git add -A`, `git add .`, `git commit -a`, `git stash -u`, `git clean`, `git reset --hard`, force push, rebase of pushed commits, or deleting branches, tags or releases. Never commit on `main`.
5. **Do not edit** anything in `docs/plan/` except `STATE.md`, and never commit `docs/plan/`. Copy acceptance tests unchanged. If an acceptance test looks wrong, STOP and report it.
6. **Do not weaken a check** to get past it: no skipped or deleted tests, no edited scripts, no loosened numbers.
7. **No new dependencies.** WhisperKit stays at 1.1.1.
8. **macOS 14 must keep working.** `Package.swift` stays `.macOS(.v14)`. Newer APIs sit behind `if #available`. New frameworks are imported with `#if canImport(…)`.
9. **Identity.** Commit with this Mac's git identity. Commit messages are one line: `Phase N: <what>`. No co-author lines.
10. **Only this phase.** No extra refactoring, renaming or formatting of code the phase does not touch.
11. If reality differs from the plan (a symbol moved, an API differs), follow the code, keep the intent, and write it under "Deviations" in the PR.

## 2. Decisions already made (do not ask again)

- Optimized for macOS 26+, still works on 14 and 15. On 14 and 15 there is only Whisper: no Apple engine and no AI notes.
- Tests run only on the user's Mac. No CI workflows.
- Every phase ends with a pre-release that contains a binary. v1.7.1 stays "Latest" until the final audit.
- Test audio is synthetic speech. The Turbo model (1.6 GB) may be downloaded when the user runs `make eval`.
- Everything stays on the Mac: no cloud speech, no cloud AI. No speaker diarization.
- Languages: English and German, often mixed, plus Farsi (Whisper only). Transcribe as spoken, never translate.

## 3. Phases

| # | File | Version | Branch | After release |
|---|---|---|---|---|
| 0 | `phase-00.md` Safety net and release rehearsal | 1.7.2 | `phase/00-safety-net` | continue |
| 1 | `phase-01.md` Recording and privacy safety | 1.8.0 | `phase/01-recording-safety` | **STOP: audit 1** |
| 2 | `phase-02.md` Stop losing speech | 1.9.0 | `phase/02-lost-speech` | continue |
| 3 | `phase-03.md` Microphone and audio quality | 1.10.0 | `phase/03-audio-quality` | continue |
| 4 | `phase-04.md` Subtitles | 1.11.0 | `phase/04-subtitles` | continue |
| 5 | `phase-05.md` Clean text and languages | 1.12.0 | `phase/05-text-language` | continue |
| 6 | `phase-06.md` Settings, dates, file names | 1.13.0 | `phase/06-settings` | continue |
| 7 | `phase-07.md` Turbo model | 1.14.0 | `phase/07-turbo` | continue |
| 8 | `phase-08.md` Coverage guard | 1.15.0 | `phase/08-coverage` | continue |
| 9 | `phase-09.md` Apple speech engine (26+) | 1.16.0 | `phase/09-apple-speech` | continue |
| 10 | `phase-10.md` Meeting notes (26+) | 1.17.0 | `phase/10-notes` | **STOP: final audit** |

Never start a phase before the previous one is released. Never do two phases in one PR.

## 4. The loop

Run these steps in order for every phase. `N` is the phase number, `V` its version.

**A. Start**
```bash
git checkout main && git pull --ff-only origin main
git status --short            # only untracked lines (??) are allowed
git checkout -b <branch>
```
Read `docs/plan/README.md` and `docs/plan/phase-NN.md`. Read the source files listed there. Post a plan of at most 8 lines, then continue without waiting.

**B. Implement.** Copy the acceptance test, then write the code and the extra tests the phase lists:
```bash
cp docs/plan/acceptance/PNNAcceptanceTests.swift Tests/InternalSoundRecorderTests/Acceptance/
```
Set both version keys in `Resources/Info.plist` to `V`. Write `ReleaseNotes/vV.md` (section 6). Update `README.md` if users will notice the change.

**C. Check.** `Scripts/check.sh N` must end with `CHECK PASSED`. Fix and repeat, at most 3 rounds.

**D. Commit, push, PR.** One to four commits.
```bash
git push -u origin <branch>
gh pr create --base main --title "Phase N: <title> (vV)" --body-file <(…)   # section 6
```

**E. STOP and ask the user.** Say exactly this, with the values filled in, and wait:
> Phase N is ready: PR #X. Please run `make verify` in Terminal and tell me the result.

Phases 2, 7, 8 and 9 also ask for `make eval` (the phase file has the command and the numbers to expect).
- User says **passed**: go to F.
- User pastes failures: fix them, run C again, commit, push, and repeat E. At most 3 rounds, then STOP (section 5).

**F. Merge.** `Scripts/merge.sh <PR number>`. It refuses unless the user's verified commit is exactly the PR head. Never merge another way.

**G. Release and binary.** `Scripts/release.sh V`. It builds from a clean checkout, tags, drafts, uploads the zip, downloads it again, compares it and publishes a pre-release. Never create releases another way.

**H. Record.** Fill the phase's row in `docs/plan/STATE.md`.

**I. Next.** Post the report (section 6). If the table in section 3 says STOP, stop and wait. Otherwise start the next phase at A.

## 5. Stop rules

Stop and report to the user, changing nothing more, when:
- `check.sh` still fails after 3 rounds, or the user's tests still fail after 3 rounds;
- `merge.sh` or `release.sh` fails for a reason other than "try again in a minute";
- you would need to break a rule in section 1, or edit an acceptance test or a script;
- a release was published wrongly. Do not delete or overwrite it. Report it.

To resume later, read `STATE.md`, `git tag --list 'v1.*'` and `gh pr list`. The current phase is the first one without a tag.

## 6. Templates

**Release notes** `ReleaseNotes/vV.md`. The first line becomes the release title. Plain English, no private data.
```markdown
# <Short title>

<One or two sentences: what changes for the user.>

- <Change 1>
- <Change 2>

### Installation
1. Download **MacAudioRecorder-vV.zip** and unzip it.
2. Move **InternalSoundRecorder.app** to Applications and open it.
3. macOS may ask you to allow the app under System Settings > Privacy & Security, and to grant Screen Recording and Microphone again, because the app is not signed with a paid Apple certificate.
```

**PR body**
```markdown
## What
<3–6 bullets>
## Files
<list>
## Tests
Acceptance: PNN. Added: <names>
## Check
<the full output of Scripts/check.sh>
## Deviations
<none, or what and why>
```

**Report after a phase** (at most 10 lines): PR link, merge commit, release link, files changed, tests added, deviations, what the user should look at once.

## 7. Save tokens

- Run scripts, not raw builds. They print a few lines and keep full logs in `build/`. Never print a full log. Search it: `grep -m5 error: build/check/tests-build.log`.
- Read only the files the phase lists. Do not re-read unchanged files.
- No sub-agents, no web browsing, no repeated summaries.

## 8. Facts already verified on this Mac (do not re-research)

| Fact | Consequence |
|---|---|
| WhisperKit's default `firstTokenLogProbThreshold` (−1.5) drops whole 30 s windows. On synthetic mixed speech, base lost 14–19 of 46 sentences with it and 11 without it. | Phase 2 |
| Retries sample with an unseeded random generator. Two runs of the same file differed, even with the fix. | Never require identical output |
| `noSpeechProb` is always 0 in 1.1.1. `result.language` is the last attempt of the last window (a German file was labelled English). | Never use either |
| `NLLanguageRecognizer` limited to en, de and fa returns nothing for Farsi. | Detect Farsi by script |
| `MockAudioGenerator` gives every sample the duration of the whole buffer, so `CMSampleBufferGetDuration` is wrong in tests. | Use sample count ÷ sample rate |
| `AVAssetWriterInput.append`: "Do not modify a CMSampleBuffer … after you have passed it". The mixer changes buffers in place. | Phase 3 copies them |
| ScreenCaptureKit delivers microphone audio in the device's native format (16 or 24 kHz for many headsets). | Phase 3 resamples |
| FoundationModels links weakly with a macOS 14 target and compiles for Intel. `verify_app.sh` checks it. | Phases 9 and 10 |
| `SpeechTranscriber` needs no speech permission. Every run of its text has an `audioTimeRange`. | Phase 9 |
| The on-device notes model has no Farsi. Its context was 8,192 tokens here and may be smaller elsewhere. About 3 s per 1,000 characters. | Phase 10 reads `contextSize` |
| `WhisperKit` is both a module and a class, so `WhisperKit.TranscriptionResult` does not compile. | Use `TranscriptionSegment` in signatures |

## 9. Audits (Claude)

Audit 1 comes after phase 1, the final audit after phase 10. Claude reads the code and the results and runs no tests. It checks that:
- acceptance tests, scripts and plan are unchanged, and no test was removed or emptied;
- new types are really used by the app, not only by tests;
- every merged commit has the user's verification, and every release was built from its tag, contains both architectures and starts on macOS 14;
- nothing private is in the repo, the PRs, the releases or the binaries;
- the numbers from `make eval` hold, and each phase did what it promised and nothing else.

After the final audit passes, v1.17.0 is promoted on the user's word: `gh release edit v1.17.0 --prerelease=false --latest`. Gemini never promotes.

## 10. Out of scope

Speaker diarization, cloud services, CI, signing with a certificate, auto-update, "regenerate notes", finishing a recording when the app quits, UI redesign. If you notice a problem here, write it in the PR under "Deviations" and leave it.
