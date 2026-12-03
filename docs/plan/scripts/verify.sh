#!/usr/bin/env bash
# FOR THE USER, NOT FOR AGENTS. Runs every test and records the verdict for this exact commit.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
export TOOLCHAINS=default
if ! [ -t 0 ] || ! [ -t 1 ]; then echo "verify.sh is run by the user in a terminal, not by an agent."; exit 3; fi
if pgrep -xq InternalSoundRecorder; then echo "Please quit InternalSoundRecorder first, so a test run can never disturb a recording."; exit 4; fi
if ! git diff --quiet HEAD --; then echo "There are uncommitted changes. Ask Gemini to commit them first."; exit 5; fi
SHA=$(git rev-parse HEAD)
mkdir -p .verify
LOG=".verify/$SHA.log"
echo "Branch $(git branch --show-current), commit $(git rev-parse --short HEAD)"
read -r -p "Press Return to run the tests... " _
${TEST_COMMAND:-xcrun --toolchain XcodeDefault swift test} > "$LOG" 2>&1
CODE=$?
COUNT=$(grep -oE 'Executed [0-9]+ tests?' "$LOG" | grep -oE '[0-9]+' | sort -n | tail -1)
COUNT=${COUNT:-0}
if [ "$CODE" = 0 ] && [ "$COUNT" -ge 28 ]; then
    { echo "PASSED $COUNT tests"; date '+%Y-%m-%d %H:%M:%S %z'; shasum -a 256 "$LOG"; } > ".verify/$SHA.txt"
    echo "PASSED: $COUNT tests. Tell Gemini: passed"
else
    { echo "FAILED (exit $CODE, $COUNT tests)"; date '+%Y-%m-%d %H:%M:%S %z'; } > ".verify/$SHA.txt"
    echo "FAILED (exit $CODE, $COUNT tests). Paste these lines to Gemini:"
    grep -E 'error:|Fatal error|failed \(' "$LOG" | sed "s#$PWD/##" | sort -u | head -10 | cut -c1-220
    exit 1
fi
