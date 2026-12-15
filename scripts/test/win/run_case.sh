#!/usr/bin/env bash
# Windows: run one space_showcase_benchmark case with optional system monitor.
#
# Usage:  bash scripts/test/win/run_case.sh <headless|window> <case> <span>
#
# Env:
#   GODOT          path to Godot_v4.8-stable_win64.exe
#   GODOT_PROC_NAME  optional process name without .exe (defaults to GODOT basename)
#
# Output: <project>/.godot/perf_runs_win/<mode>_<case>_<span>_<stamp>/

set -u
MODE="${1:?usage: run_case.sh <headless|window> <case> <span>}"
CASE="${2:?case}"
SPAN="${3:?span}"

# 自动化进程默认静音；设为 0 可验收音效，不影响编辑器启动的游戏。
export AUTOMATED_TEST_MUTE_AUDIO="${AUTOMATED_TEST_MUTE_AUDIO:-1}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
GODOT="${GODOT:?set GODOT to your Godot_v4.8-stable_win64.exe path}"
GODOT_FILE="${GODOT##*[\\/]}"
PROC_NAME="${GODOT_PROC_NAME:-${GODOT_FILE%.[Ee][Xx][Ee]}}"
OUTROOT="$ROOT/.godot/perf_runs_win"
STAMP=$(date +%Y%m%d_%H%M%S)
RUN="$OUTROOT/${MODE}_${CASE}_${SPAN}_${STAMP}"
mkdir -p "$RUN"

GPU_EVERY=2
if [ "$MODE" = "headless" ]; then
	GPU_EVERY=0
fi

ARGS=(--path "$ROOT" --rendering-method gl_compatibility --audio-driver Dummy)
if [ "$MODE" = "headless" ]; then
	ARGS+=(--headless)
else
	ARGS+=(--resolution 2200x1200)
fi
ARGS+=(-s res://scripts/test/space_showcase_benchmark.gd -- "--case=$CASE" "--span=$SPAN" --probe=0 --seed=1 "--out=$RUN")
if [ "$MODE" = "window" ]; then
	ARGS+=(--vsync=0 --max-fps=0)
fi

echo "run start case=$CASE span=$SPAN mode=$MODE dir=$RUN"
"$GODOT" "${ARGS[@]}" > "$RUN/godot_stdout.log" 2> "$RUN/godot_stderr.log" &
GPID=$!
echo "godot bash_pid=$GPID (monitor resolves Win32 pid by -ProcessName)"

powershell -NoProfile -ExecutionPolicy Bypass -File "$HERE/bench_monitor.ps1" \
	-ProcessId "$GPID" -ProcessName "$PROC_NAME" \
	-OutCsv "$RUN/monitor.csv" -IntervalSec 1 -GpuEvery "$GPU_EVERY" &
MOPID=$!

wait "$GPID"
EC=$?
wait "$MOPID"

echo "run end exitcode=$EC dir=$RUN"
echo "--- godot stdout tail ---"
tail -12 "$RUN/godot_stdout.log"
echo "--- summary.json ---"
if [ -f "$RUN/summary.json" ]; then
	head -c 500 "$RUN/summary.json"
	echo
fi
exit "$EC"
