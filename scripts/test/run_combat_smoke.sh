#!/bin/sh
# 本地冒烟。不接远程 CI。先让自动加载就绪，再跑名册和弹池检查。
# 启用提交钩子（另一步，不由本脚本改 git config）：
#   git config core.hooksPath .githooks
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
GODOT=${GODOT:-/Applications/Godot/Godot.app/Contents/MacOS/Godot}
export AUTOMATED_TEST_MUTE_AUDIO=1
export CPP_DRAW_TEST_SCRIPT=res://scripts/test/combat_smoke_check.gd
exec "$GODOT" --headless --path "$ROOT" -s res://scripts/test/deferred_check_runner.gd
