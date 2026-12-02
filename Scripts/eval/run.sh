#!/usr/bin/env bash
# FOR THE USER, NOT FOR AGENTS. Measures transcription quality on this Mac and prints numbers, never text.
# Usage: Scripts/eval/run.sh [model] [audio files...]      No files means the synthetic speech.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
export TOOLCHAINS=default
if ! [ -t 0 ] || ! [ -t 1 ]; then echo "run.sh is run by the user in a terminal, not by an agent."; exit 3; fi
MODEL=${1:-openai_whisper-base}
shift || true
BASE="$HOME/Library/Caches/InternalSoundRecorderEval"
SPEECH="$BASE/speech"
OUT="$BASE/run-$MODEL"
[ -f "$SPEECH/mix_far.ref.json" ] || python3 -I Scripts/eval/gen_speech.py "$SPEECH"
xcrun --toolchain XcodeDefault swift build -c release --product TranscribeEval > "$BASE/build.log" 2>&1 || { grep error: "$BASE/build.log" | head -5; exit 1; }
BIN="$(xcrun --toolchain XcodeDefault swift build -c release --show-bin-path)/TranscribeEval"
mkdir -p "$OUT"
find "$OUT" -maxdepth 1 -type f \( -name "*.json" -o -name "*.srt" \) -delete
if [ $# -gt 0 ]; then FILES=("$@"); else FILES=("$SPEECH"/*.wav); fi
"$BIN" --model "$MODEL" --out "$OUT" "${FILES[@]}"
echo "model $MODEL @ $(git rev-parse --short HEAD)"
python3 -I Scripts/eval/score.py "$SPEECH" "$OUT"
