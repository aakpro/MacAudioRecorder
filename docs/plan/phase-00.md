# Phase 0: Safety net and release rehearsal (v1.7.2)

**Goal:** make the tests harmless, keep private files out of git, install the scripts, and rehearse one full release. No change in app behaviour.

**Why first:** today one test quits any running copy of the app (it could cut off a meeting), and another transcribes a real recording and overwrites its subtitles and notes.

**Read:** `SingleInstanceManager.swift`, `SingleInstanceManagerTests.swift`, `TranscriptionTests.swift`, `Makefile`, `Scripts/bundle_app.sh`, `.gitignore`.

## Do

1. **Scripts.** Copy these unchanged from `docs/plan/scripts/` to `Scripts/` and keep them executable: `bundle_app.sh` (replaces the old one, which hid build errors and silently fell back to one architecture), `verify_app.sh`, `check.sh`, `verify.sh`, `merge.sh`, `release.sh`.
2. **Makefile.** Replace the `test` target and add two:
   ```make
   # Run by the user in a terminal. Agents never run tests.
   test: verify

   verify:
   	@./Scripts/verify.sh

   check:
   	@./Scripts/check.sh $(PHASE)
   ```
   Add `verify check` to `.PHONY`, and update the `help` text.
3. **`.gitignore`.** Append:
   ```
   # Private: recordings, transcripts and analysis
   /MacAudioRecorder Transcription Report/
   /.verify/
   *.m4a
   *.caf
   *.wav
   *.aiff
   *.srt
   *_Transcript.txt
   *_Notes.md
   *.markers.txt
   *.markers.json
   ```
   Do **not** add `docs/plan/` (an ignored plan may become unreadable for you). Just never stage it.
4. **`SingleInstanceManager`.** Make the apps to quit injectable:
   ```swift
   public protocol TerminableApp: AnyObject {
       var processIdentifier: pid_t { get }
       @discardableResult func terminate() -> Bool
   }
   extension NSRunningApplication: TerminableApp {}

   @discardableResult
   public func enforceSingleInstance(others given: [any TerminableApp]? = nil) -> Int
   ```
   `nil` means `findOtherRunningInstances()`, as today. The rest of the method stays the same.
5. **Tests.**
   - Delete `testEnforceSingleInstanceExecution` (replaced by the acceptance test).
   - Delete `testWhisperKitInitialization` and `import WhisperKit` in `TranscriptionTests.swift`. No test may load a model, use the network, or touch a path outside the temporary folder.
6. **README.** In "Running Tests": the command is `make verify`, it is run by the user, and remove the fixed test count. In the Makefile table, replace `make test` with `make verify` and add `make check PHASE=N`.

## Don't

Change any other source file, or fix other problems you see.

## User looks at

Nothing. The app behaves as before.

## Release notes: bullets

- Safer development: tests can no longer quit the app or change recordings.
- Builds now fail loudly instead of silently producing a single-architecture app.

## Done when

`Scripts/check.sh 0` passes, the user says passed, PR merged, v1.7.2 published as a pre-release with `MacAudioRecorder-v1.7.2.zip`, and v1.7.1 is still Latest.
