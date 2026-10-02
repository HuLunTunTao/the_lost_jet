#!/usr/bin/env bash
# Serial independent Godot processes for space_showcase_benchmark.
# Usage:
#   scripts/test/run_space_showcase_bench.sh --case=baseline --span=short --runs=3
set -euo pipefail

# 自动化进程默认静音；设为 0 可验收音效，不影响编辑器启动的游戏。
export AUTOMATED_TEST_MUTE_AUDIO="${AUTOMATED_TEST_MUTE_AUDIO:-1}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GODOT="${GODOT:-/Applications/Godot/Godot.app/Contents/MacOS/Godot}"
CASE="baseline"
SPAN="short"
RUNS=1
PROBE=0
SEED=1
HEADLESS=1
EXTRA=()
STAMP="$(date +%Y%m%d_%H%M%S)"
OUT_ROOT="${OUT_ROOT:-$ROOT/.godot/perf_runs/$STAMP}"
REVISION="$(git -C "$ROOT" rev-parse HEAD)"

while [[ $# -gt 0 ]]; do
	case "$1" in
		--case=*) CASE="${1#*=}" ;;
		--span=*) SPAN="${1#*=}" ;;
		--runs=*) RUNS="${1#*=}" ;;
		--probe=*) PROBE="${1#*=}" ;;
		--seed=*) SEED="${1#*=}" ;;
		--headed) HEADLESS=0 ;;
		--out=*) OUT_ROOT="${1#*=}" ;;
		*) EXTRA+=("$1") ;;
	esac
	shift
done

mkdir -p "$OUT_ROOT"
echo "revision=$REVISION workspace=$(git -C "$ROOT" status --porcelain | wc -l | tr -d ' ') dirty files" | tee "$OUT_ROOT/meta.txt"
echo "godot=$GODOT case=$CASE span=$SPAN runs=$RUNS probe=$PROBE seed=$SEED headless=$HEADLESS" | tee -a "$OUT_ROOT/meta.txt"

for i in $(seq 1 "$RUNS"); do
	RUN_DIR="$OUT_ROOT/${CASE}_run${i}"
	mkdir -p "$RUN_DIR"
	ARGS=(--path "$ROOT" -s res://scripts/test/space_showcase_benchmark.gd --
		"--case=$CASE" "--span=$SPAN" "--out=$RUN_DIR" "--probe=$PROBE" "--seed=$SEED" "--revision=$REVISION")
	if [[ "$HEADLESS" -eq 1 ]]; then
		CMD=("$GODOT" --headless "${ARGS[@]}" "${EXTRA[@]+"${EXTRA[@]}"}")
	else
		CMD=("$GODOT" --display-driver macos "${ARGS[@]}" "${EXTRA[@]+"${EXTRA[@]}"}")
	fi
	echo "run $i: ${CMD[*]}" | tee "$RUN_DIR/command.txt"
	"${CMD[@]}" | tee "$RUN_DIR/stdout.log"
done

echo "serial_runs_complete $OUT_ROOT"
