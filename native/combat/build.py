#!/usr/bin/env python3
"""在选定 Python 环境运行 SCons，保留完整日志与墙钟构建耗时。"""
import argparse
import datetime
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import time

root = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("--label", default="build")
parser.add_argument("--scons-path", default="")
args, forwarded = parser.parse_known_args()
env = os.environ.copy()
if importlib.util.find_spec("SCons") is None:
    # 使用当前 Python 执行 SCons 的纯 Python 模块，不修改用户环境。
    candidates = [Path(args.scons_path)] if args.scons_path else list(
        Path("/opt/homebrew/opt/scons/libexec/lib").glob("python*/site-packages")
    )
    found = next((p for p in candidates if (p / "SCons").is_dir()), None)
    if found is None:
        sys.exit("SCons missing: install in selected Python or pass --scons-path")
    env["PYTHONPATH"] = str(found) + os.pathsep + env.get("PYTHONPATH", "")
lock = json.loads((root / "dependency.json").read_text())
revision = subprocess.check_output(["git", "-C", str(root / "vendor/godot-cpp"), "rev-parse", "HEAD"], text=True).strip()
if revision != lock["commit"]:
    sys.exit("godot-cpp revision differs from dependency.json")
output = root.parents[1] / ".godot/perf_runs/cpp_draw/builds"
output.mkdir(parents=True, exist_ok=True)
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
log_path = output / (stamp + ".log")
command = [sys.executable, "-m", "SCons", "-j8", "lto=none", "precision=single"] + forwarded
started = time.perf_counter()
with log_path.open("w") as log:
    result = subprocess.run(command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
row = {"label": args.label, "utc": stamp, "seconds": time.perf_counter() - started,
       "exit_code": result.returncode, "python": sys.executable, "command": command,
       "godot_cpp": revision, "log": str(log_path)}
with (output / "timings.jsonl").open("a") as stream:
    stream.write(json.dumps(row) + "\n")
print(json.dumps(row))
if result.returncode:
    print(log_path.read_text()[-12000:])
sys.exit(result.returncode)
