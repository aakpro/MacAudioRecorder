#!/usr/bin/env bash
# Builds and checks the working tree for one phase. Never runs tests.
# Usage: Scripts/check.sh <phase>      e.g. Scripts/check.sh 3
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
PHASE=$((10#${1:?usage: Scripts/check.sh <phase>}))
export TOOLCHAINS=default
SWIFT=(xcrun --toolchain XcodeDefault swift)
VERSIONS=(1.7.2 1.8.0 1.9.0 1.10.0 1.11.0 1.12.0 1.13.0 1.14.0 1.15.0 1.16.0 1.17.0)
VERSION=${VERSIONS[$PHASE]:?unknown phase}
CORE=Sources/InternalSoundRecorderCore
PLAN=docs/plan
LOG=build/check
mkdir -p "$LOG"
FAILED=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s: %s\n' "$1" "$(head -3 <<<"${2:-}" | cut -c1-160 | paste -sd'|' -)"; FAILED=1; }

# absent <first phase> <last phase> <label> <regex> <paths...>   the regex must not match
absent() {
    local from=$1 to=$2 label=$3 regex=$4; shift 4
    [ "$PHASE" -ge "$from" ] && [ "$PHASE" -le "$to" ] || return 0
    local hits; hits=$(git grep -nE --untracked "$regex" -- "$@" 2>/dev/null)
    [ -z "$hits" ] && pass "$label" || fail "$label" "$hits"
}
# present <first phase> <last phase> <label> <regex> <paths...>  the regex must match
present() {
    local from=$1 to=$2 label=$3 regex=$4; shift 4
    [ "$PHASE" -ge "$from" ] && [ "$PHASE" -le "$to" ] || return 0
    git grep -qE --untracked "$regex" -- "$@" 2>/dev/null && pass "$label" || fail "$label" "not found: $regex in $*"
}

echo "check phase $PHASE (v$VERSION) on $(git branch --show-current) @ $(git rev-parse --short HEAD)"

# Privacy
hits=$( { git ls-files; git diff --cached --name-only; } | sort -u | grep -E '^MacAudioRecorder Transcription Report/|^docs/plan/|^\.verify/|\.(m4a|caf|wav|aiff?|srt)$|_Transcript\.txt$|_Notes\.md$|\.markers\.(txt|json)$')
[ -z "$hits" ] && pass "no private files in git" || fail "no private files in git" "$hits"
absent 0 10 "no personal paths" '/Users/[A-Za-z0-9]' Sources Tests Scripts Makefile README.md ReleaseNotes
absent 0 10 "tests load no real model" 'WhisperKit\(|getWhisperKit|LanguageModelSession\(|SpeechAnalyzer\(' Tests
absent 0 10 "no skipped tests" 'XCTSkip|func (x|disabled_)test' Tests
absent 0 10 "no new dependency" 'package\(url: "https://github.com/([^a]|a[^r]|ar[^g])' Package.swift

# Plan integrity
if [ -f "$PLAN/SHA256SUMS" ]; then
    (cd "$PLAN" && shasum -a 256 -c SHA256SUMS --quiet > /dev/null 2>&1) && pass "plan unchanged" || fail "plan unchanged" "docs/plan differs from SHA256SUMS"
    for n in $(seq 0 "$PHASE"); do
        f=$(printf 'P%02dAcceptanceTests.swift' "$n")
        cmp -s "$PLAN/acceptance/$f" "Tests/InternalSoundRecorderTests/Acceptance/$f" || fail "acceptance tests" "$f is missing or edited"
    done
    [ -n "$(find Tests/InternalSoundRecorderTests/Acceptance -name 'P*.swift' 2>/dev/null)" ] && pass "acceptance tests copied"
else
    fail "plan unchanged" "docs/plan/SHA256SUMS not found"
fi

# Scripts stay as delivered. bundle_app.sh changes once, in phase 9.
changed=""
for f in verify_app check verify merge release bundle_app; do
    [ "$f" = bundle_app ] && [ "$PHASE" -ge 9 ] && continue
    cmp -s "$PLAN/scripts/$f.sh" "Scripts/$f.sh" || changed+="$f.sh "
done
if [ "$PHASE" -ge 2 ]; then for f in gen_speech.py score.py run.sh; do cmp -s "$PLAN/eval/$f" "Scripts/eval/$f" || changed+="eval/$f "; done; fi
[ -z "$changed" ] && pass "scripts unchanged" || fail "scripts unchanged" "$changed"

# Tests may not disappear
ALLOWED='^(testWhisperKitInitialization|testEnforceSingleInstanceExecution'
[ "$PHASE" -ge 4 ] && ALLOWED+='|testWordLevelSegmentsAggregatedIntoSmartSubtitles'
[ "$PHASE" -ge 6 ] && ALLOWED+='|testSpeechTranscriptionServiceInitializationAndLocales'
ALLOWED+=')$'
names() { grep -hoE 'func test[A-Za-z0-9_]+' | sed 's/func //' | sort -u; }
git grep -hE 'func test[A-Za-z0-9_]+' d1725bf -- Tests | names > "$LOG/tests-old.txt"
git grep -h --untracked -E 'func test[A-Za-z0-9_]+' -- Tests | names > "$LOG/tests-new.txt"
hits=$(comm -23 "$LOG/tests-old.txt" "$LOG/tests-new.txt" | grep -vE "$ALLOWED")
[ -z "$hits" ] && pass "no test removed" || fail "no test removed" "$hits"

# Phase rules. They stay active in later phases.
absent  1 10 "speech never leaves this Mac" 'requiresOnDeviceRecognition = (false|requireOnDevice)|requireOnDevice: false' Sources
present 1 10 "pause is wired" 'PauseCoordinator\(' $CORE/State/RecordingManager.swift
present 1 10 "app filter is wired" 'Self\.resolveTargets\(' $CORE/Core/AudioCaptureService.swift
present 2 10 "first-token rule is off" 'firstTokenLogProbThreshold = nil' $CORE
absent  2 10 "no measured regressions" 'promptTokens|chunkingStrategy|noSpeechProb|contextualStrings' $CORE
present 2 10 "decoder options are wired" 'WhisperDecoding\.makeOptions' $CORE
absent  2 10 "system locale never picks Farsi" 'decodeOptions\.language = "fa"' $CORE
absent  3 10 "no hard clipping" 'vDSP_vclip' $CORE/Core/AudioMixer.swift
present 3 10 "resampler is wired" 'MicrophoneResampler\(' $CORE/Core/AudioMixer.swift
present 3 10 "limiter is wired" 'SoftLimiter\.' $CORE/Core/AudioMixer.swift
present 3 10 "stem copy is wired" 'deepCopyPCM\(\)' $CORE/Core/AudioCaptureService.swift
absent  4 10 "old subtitle code is gone" 'aggregatedPhrases|wrapSubtitleText' Sources
present 4 10 "subtitle builder is wired" 'SubtitleBuilder\.' $CORE/Models/TranscriptionResult.swift
present 5 10 "cleanup is wired" 'TranscriptPostProcessor\.process' $CORE
present 5 10 "language analysis is wired" 'LanguageAnalyzer\.annotate' $CORE
present 5 10 "transcript formatter is wired" 'TranscriptFormatter\.plainText' $CORE
absent  5 10 "unreliable language is unused" 'res\.language' $CORE
absent  6 10 "settings are not reset" 'settings: RecordingSettings = \.default' $CORE/State
present 6 10 "settings store is wired" 'SettingsStore' $CORE/State/RecordingManager.swift
absent  6 10 "no second language picker" 'transcriptionSecondaryLocale' Sources
present 7 10 "model manager is wired" 'WhisperModelManager\(' Sources
absent  7 10 "models stay out of Documents" 'WhisperKit\(model:' $CORE
present 8 10 "coverage guard is wired" 'CoverageGuard\.fill' $CORE
absent  9 10 "old Apple engine is gone" 'SFSpeech' Sources
present 9 10 "engine runner is wired" 'EngineRunner\.run' $CORE
present 9 10 "current SDK is linked" 'platform_version' Scripts/bundle_app.sh
present 10 10 "notes generator is wired" 'MeetingNotesGenerator\(' $CORE
present 10 10 "old systems are guarded" 'canImport\(FoundationModels\)' $CORE

# Version and notes
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)" = "$VERSION" ] && pass "version" || fail "version" "Info.plist is not $VERSION"
[ -s "ReleaseNotes/v$VERSION.md" ] && pass "release notes" || fail "release notes" "ReleaseNotes/v$VERSION.md is missing"
grep -qF '.macOS(.v14)' Package.swift && pass "still supports macOS 14" || fail "still supports macOS 14" "Package.swift platforms changed"

# Build only. Tests are compiled, not run.
if "${SWIFT[@]}" build --build-tests > "$LOG/tests-build.log" 2>&1; then pass "code and tests compile"; else fail "code and tests compile" "$(grep -E 'error:' "$LOG/tests-build.log" | sort -u)"; fi
if Scripts/bundle_app.sh > "$LOG/bundle.log" 2>&1; then
    if out=$(Scripts/verify_app.sh build/InternalSoundRecorder.app "$VERSION"); then pass "universal app"; else fail "universal app" "$out"; fi
else
    fail "universal app" "$(cat "$LOG/bundle.log")"
fi

[ "$FAILED" = 0 ] && echo "CHECK PASSED" || echo "CHECK FAILED"
exit "$FAILED"
