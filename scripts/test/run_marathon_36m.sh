#!/usr/bin/env bash
# 36 分钟 marathon（2160s 采样 + 10s 预热），验证 FLEE 聚堆是否缓解。
set -euo pipefail
# 自动化进程默认静音；设为 0 可验收音效，不影响编辑器启动的游戏。
export AUTOMATED_TEST_MUTE_AUDIO="${AUTOMATED_TEST_MUTE_AUDIO:-1}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GODOT="${GODOT:-/Applications/Godot/Godot.app/Contents/MacOS/Godot}"
OUT="${1:-$ROOT/.godot/perf_runs/marathon_36m_$(date +%Y%m%d_%H%M%S)}"
mkdir -p "$OUT"
echo "marathon_36m output -> $OUT"

CAFFEINATE=()
if [[ "$(uname -s)" == "Darwin" ]] && command -v caffeinate >/dev/null 2>&1; then
	CAFFEINATE=(caffeinate -dims)
	echo "caffeinate: preventing display/idle/disk sleep for this run"
fi

"${CAFFEINATE[@]}" "$GODOT" --display-driver macos --resolution 2200x1200 --rendering-method gl_compatibility \
  --path "$ROOT" -s res://scripts/test/space_showcase_benchmark.gd -- \
  --case=baseline --span=marathon_36m --probe=0 --seed=1 --vsync=0 --max-fps=0 \
  --out="$OUT" 2>&1 | tee "$OUT/run.log"
