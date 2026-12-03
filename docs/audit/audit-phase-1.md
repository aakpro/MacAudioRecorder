# Audit 1 (Phases 0–1)

Date: 2026-12-02. Main at 972751e, PRs #2 and #3, releases v1.7.2 and v1.8.0. Result: passed.

**Audit passed.** I found nothing to fix. I ran no tests and didn't touch the repo, only read code, `.verify/` records and GitHub data. I downloaded the two release zips into the scratchpad and deleted them afterwards.

**1. Plan, scripts and tests unchanged**
- The SHA-256 of `docs/plan/SHA256SUMS` is `21f02f30…55a9`, the same as at handover. `shasum -c` reports every plan file OK.
- All six `Scripts/*.sh` files are byte-identical to `docs/plan/scripts/`. `P00AcceptanceTests.swift` and `P01AcceptanceTests.swift` are identical to `docs/plan/acceptance/`.
- Phases 0–1 removed only `testEnforceSingleInstanceExecution` and `testWhisperKitInitialization`, and both are on the allowlist in `Scripts/check.sh`. No other test was removed, emptied or skipped. The only added non-acceptance test is the settings round-trip in `RecordingSessionTests`, as phase 1 specified.

**2. New types are used by the app**
- `TerminableApp`:
  - `NSRunningApplication` conforms to it.
  - `enforceSingleInstance(others:)` is called from `InternalSoundRecorderApp.swift:14` with the default `nil`.
- `PauseCoordinator`:
  - `RecordingManager` owns it and routes `pauseRecording`, `resumeRecording`, `systemWillSleep` and `systemDidWake` through `apply`.
  - `apply` pauses or resumes all three writers (main and both stems), and flushes on pause.
  - Recovery sets `status = pause.statusAfterRecovery()`.
  - `reset()` is called in `startRecording` and at the end of `stopRecording`.
- `CaptureTargets` and `AudioCaptureError`:
  - `startCapture` switches on `Self.resolveTargets(…)` and throws `.noTargetAppRunning` for `.noneRunning`.
  - Both `RecordingManager` call sites (start and recovery) pass `targetMode`.
  - The three stored callbacks are cleared in the `catch` block.
- Speech:
  - `requiresOnDeviceRecognition = true` is hard-set, there is no retry without it, and no `preferOnDevice` references remain in `Sources`.
  - The macOS 14 guard (`supportsMicrophoneCapture`) is used in both the menu and the settings view.

**3. Verification records and releases**
- `.verify/7d766c8….txt` says PASSED, 30 tests, and `.verify/e646cd2….txt` says PASSED, 43 tests. Both log hashes match the records, and the verified commits are the PR head commits (7d766c8 and e646cd2).
- The tags point at the merge commits: `v1.7.2` at `2ea5fde` and `v1.8.0` at `972751e`. The trees are identical to the verified commits.
- Both releases are pre-releases, each with a single zip. The asset digests match the SHA-256 printed in the release notes. `v1.7.1` is still Latest.
- Both binaries are `x86_64 arm64`, with `minos 14.0` on both slices, `LSMinimumSystemVersion` 14.0, and the right version in `Info.plist`.

**4. Nothing private, and no scope creep**
- `docs/` is still untracked and appears in no branch history. No recordings, transcripts, `.verify/` files or `/Users/…` paths are tracked at HEAD.
- The two PR bodies, the commit messages and the release notes are clean. The only added lines mentioning personal names are `REPO=aakpro/MacAudioRecorder` in the plan's own scripts and the word "Gemini" in script messages.
- A `strings` scan of both app bundles found no `/Users/…`, usernames or emails.
- Phase 0 changed exactly what `phase-00.md` lists, and phase 1 exactly what `phase-01.md` lists. Both PR files lists match, and both PRs report "Deviations: none".

**Notes, not findings**
- The old `testWhisperKitInitialization`, deleted in phase 0, had a hardcoded `/Users/aakpro/Music/…` recording path. It is gone from HEAD but still in history before v1.7.2. That predates the phases and is only a filename.
- `docs/plan/STATE.md` still says "Audit 1: not done". Gemini owns that file, so I left it.
- As far as I know, the phase 2 go-ahead from audit 1 is yours to give.