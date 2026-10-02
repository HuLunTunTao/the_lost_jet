#!/usr/bin/env python3
"""串行独立进程、交错 A/B；原始数据留 .godot，失焦数据不作为有效窗口成绩。"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--suite", choices=["checks", "micro", "scale", "baseline", "medium", "probe", "long", "smoke"], required=True)
parser.add_argument("--runs", type=int, default=3)
parser.add_argument("--counts", default="128,512,2048,8192")
parser.add_argument("--out", default=".godot/perf_runs/cpp_draw")
parser.add_argument("--godot", default="/Applications/Godot/Godot.app/Contents/MacOS/Godot")
args = parser.parse_args()
base = root / args.out
base.mkdir(parents=True, exist_ok=True)


def run(name, backend, engine_args, user_args=(), values=None, window=False):
    output = base / name
    output.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.setdefault("AUTOMATED_TEST_MUTE_AUDIO", "1")
    env.update(COMBAT_DRAW_BACKEND=backend, CPP_DRAW_OUT=str(output))
    env.update(values or {})
    # -s 提前解析旧 PlaneHud/JetPlane 会在自动加载注册前引用 Global；延迟到树初始化后。
    if "-s" in engine_args:
        engine_args = list(engine_args)
        index = engine_args.index("-s") + 1
        env["CPP_DRAW_TEST_SCRIPT"] = engine_args[index]
        engine_args[index] = "res://scripts/test/deferred_check_runner.gd"
    command = [args.godot, "--path", str(root), "--rendering-method", "gl_compatibility",
               "--log-file", str(output / "engine.log")]
    command += (["--display-driver", "macos", "--resolution", "2200x1200"] if window else ["--headless"])
    command += engine_args
    if user_args:
        command += ["--"] + list(user_args)
    print("start", name, flush=True)
    started = time.perf_counter()
    with (output / "stdout.log").open("w") as log:
        process = subprocess.Popen(command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
        if window:
            # 只在预热初段前置该游戏 PID；采样中不抢回焦点、不掩盖失焦。
            for _ in range(3):
                time.sleep(0.5)
                if process.poll() is not None:
                    break
                subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of first process whose unix id is {process.pid} to true'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            code = process.wait(timeout=250)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=10)
            raise RuntimeError("Godot exceeded timeout: " + name)
    (output / "command.json").write_text(json.dumps({"command": command, "audio_mute_requested": env["AUTOMATED_TEST_MUTE_AUDIO"], "backend": backend, "values": values,
                                                     "seconds": time.perf_counter() - started, "exit_code": code}, indent=2))
    log_text = (output / "stdout.log").read_text()
    if code != 0 or "SCRIPT ERROR" in log_text:
        print(log_text[-8000:])
        raise RuntimeError("Godot failed: " + name)
    summary = output / "summary.json"
    if summary.exists():
        row = json.loads(summary.read_text())
        print("done", name, json.dumps({k: row[k] for k in ["mean_fps", "p95_frame_ms", "window_run_valid", "backend"] if k in row}), flush=True)
        if window and not row.get("window_run_valid", False):
            raise RuntimeError("Invalid window run: " + name)
    else:
        print("done", name, flush=True)


if args.suite == "checks":
    for backend in ["script", "native"]:
        for check in ["projectile_draw_check", "projectile_pool_check", "kinetic_projectile_check", "batched_multimesh_aabb_check", "space_showcase_check"]:
            run("checks/" + backend + "_" + check, backend, ["-s", "res://scripts/test/" + check + ".gd"],
                window=check == "projectile_pool_check")
elif args.suite == "micro":
    for repeat in range(args.runs):
        for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
            run(f"micro/{backend}_{repeat + 1}", backend, ["-s", "res://scripts/test/projectile_draw_benchmark.gd"])
elif args.suite == "scale":
    for count in [int(value) for value in args.counts.split(",")]:
        for mode in ["draw", "full"]:
            for repeat in range(args.runs):
                for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
                    run(f"scale/{mode}_{count}_{backend}_{repeat + 1}", backend,
                        ["res://scene/test/kinetic_draw_scale.tscn"],
                        values={"CPP_DRAW_COUNT": str(count), "CPP_DRAW_MODE": mode}, window=True)
elif args.suite == "smoke":
    for backend in ["script", "native"]:
        run("smoke/" + backend + "_loadout", backend, ["-s", "res://scripts/test/ship_loadout_draw_check.gd"], window=True)
else:
    for repeat in range(args.runs):
        for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
            span = "long" if args.suite == "long" else ("medium" if args.suite == "medium" else "short")
            run(f"{args.suite}/{backend}_{repeat + 1}", backend,
                ["-s", "res://scripts/test/space_showcase_benchmark.gd"],
                ["--case=baseline", "--span=" + span, "--probe=" + ("1" if args.suite == "probe" else "0"),
                 "--seed=1", "--vsync=0", "--max-fps=0", "--out=" + str(base / args.suite / f"{backend}_{repeat + 1}")],
                window=args.suite != "probe")
