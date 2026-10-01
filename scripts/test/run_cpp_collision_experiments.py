#!/usr/bin/env python3
"""第二项迁移诊断：独立进程对照细分探针，输出仍留在 .godot。"""
import argparse
import json
import hashlib
import os
from pathlib import Path
import re
import subprocess
import time

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--suite", choices=["profile", "checks", "interface", "battle"], required=True)
parser.add_argument("--runs", type=int, default=3)
parser.add_argument("--span", choices=["short", "medium"], default="short")
parser.add_argument("--godot", default="/Applications/Godot/Godot.app/Contents/MacOS/Godot")
args = parser.parse_args()
base = root / ".godot/perf_runs/cpp_collision_v2"


def check_profile_source():
    text = (root / "scripts/entity/ship/projectile_pool.gd").read_text()
    methods = list(re.finditer(r"^func ", text, re.M))
    spans = {text[m.start() + 5:].split("(", 1)[0]: text[m.start():methods[i + 1].start() if i + 1 < len(methods) else len(text)]
             for i, m in enumerate(methods)}
    expected = json.loads((root / "scripts/test/projectile_collision_profile.json").read_text())
    for name, digest in expected.items():
        if hashlib.sha256(spans[name].encode()).hexdigest() != digest:
            raise RuntimeError("profile copy is stale: " + name)


def run(name, script, detail="0", user_args=(), candidate="script", window=False, order="script_first"):
    out = base / name
    out.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.update(COMBAT_DRAW_BACKEND="native", COMBAT_SIM_DETAIL=detail,
               COMBAT_CANDIDATE_BACKEND=candidate, CPP_COLLISION_ORDER=order,
               CPP_DRAW_TEST_SCRIPT="res://scripts/test/" + script + ".gd", CPP_COLLISION_OUT=str(out))
    command = [args.godot, "--path", str(root), "--log-file", str(out / "engine.log")]
    command += (["--display-driver", "macos", "--rendering-method", "gl_compatibility", "--resolution", "2200x1200"]
                if window else ["--headless"])
    command += ["-s", "res://scripts/test/deferred_check_runner.gd"]
    if user_args:
        command += ["--"] + list(user_args) + ["--out=" + str(out)]
    sources = ["scripts/test/projectile_candidate_roster.gd", "scripts/ground/combat_roster.gd",
               "scripts/entity/ship/projectile_pool.gd", "native/combat/core/combat_candidate_index.cpp",
               "native/combat/godot/combat_candidate_query.cpp",
               "native/combat/bin/libcombat.macos.template_debug.arm64.dylib"]
    fingerprints = {name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in sources}
    (out / "command.json").write_text(json.dumps({"command": command, "detail": detail,
        "candidate_backend": candidate, "source_sha256": fingerprints}, indent=2))
    print("start", name, flush=True)
    with (out / "stdout.log").open("w") as log:
        process = subprocess.Popen(command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
        if window:
            for _ in range(3):
                time.sleep(0.5)
                if process.poll() is not None:
                    break
                subprocess.run(["osascript", "-e", f'tell application "System Events" to set frontmost of first process whose unix id is {process.pid} to true'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            code = process.wait(timeout=120)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=10)
            raise RuntimeError("check timed out: " + name)
    log_text = (out / "stdout.log").read_text()
    if code or "SCRIPT ERROR" in log_text or "projectile_candidate_roster:" in log_text:
        print(log_text[-8000:])
        raise RuntimeError("check failed: " + name)
    if script == "space_showcase_benchmark":
        row = json.loads((out / "summary.json").read_text())
        if window:
            if not row.get("window_run_valid", False):
                raise RuntimeError("invalid foreground window run: " + name)
            if candidate == "native" and (row["env"]["candidate_force_linear"] or
                    not row["env"]["candidate_roster_script"].endswith("projectile_candidate_roster.gd")):
                raise RuntimeError("native candidate experiment used script fallback: " + name)
            print("done", name, "FPS=", row["mean_fps"], "P95=", row["p95_frame_ms"], flush=True)
        else:
            print("done", name, "sim_avg_us=", row["probe"]["timing"]["ProjectilePool.sim"]["avg_us"], flush=True)
    else:
        print("done", name, flush=True)


if args.suite == "profile":
    check_profile_source()
    for repeat in range(args.runs):
        for mode in (["coarse", "detail"] if repeat % 2 == 0 else ["detail", "coarse"]):
            run(f"profile/{mode}_{repeat + 1}", "space_showcase_benchmark", "1" if mode == "detail" else "0",
                ["--case=baseline", "--span=short", "--probe=1", "--seed=1", "--vsync=0", "--max-fps=0"])
elif args.suite == "checks":
    check_profile_source()
    for check in ["kinetic_projectile_check", "projectile_collision_contract_check", "batched_multimesh_aabb_check"]:
        run("checks/" + check, check)
elif args.suite == "interface":
    for repeat in range(args.runs):
        run(f"interface/run_{repeat + 1}", "projectile_collision_interface_benchmark",
            order="native_first" if repeat % 2 else "script_first")
else:
    for repeat in range(args.runs):
        for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
            run(f"battle_{args.span}/{backend}_{repeat + 1}", "space_showcase_benchmark",
                user_args=["--case=baseline", "--span=" + args.span, "--probe=0", "--seed=1", "--vsync=0", "--max-fps=0"],
                candidate=backend, window=True)
