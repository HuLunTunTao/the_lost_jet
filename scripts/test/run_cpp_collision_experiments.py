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
parser.add_argument("--suite", choices=["profile", "checks", "interface", "battle", "smoke", "npc-battle"], required=True)
parser.add_argument("--runs", type=int, default=3)
parser.add_argument("--targets", default="150,600,2400")
parser.add_argument("--span", choices=["short", "medium", "long"], default="short")
parser.add_argument("--godot", default="/Applications/Godot/Godot.app/Contents/MacOS/Godot")
parser.add_argument("--launch-services", action="store_true")
parser.add_argument("--profile-backend", choices=["script", "native", "auto"], default="native")
parser.add_argument("--profile-window", action="store_true")
parser.add_argument("--out-base", type=Path)
parser.add_argument("--npc-backend", choices=["script", "native", "auto"], default="script")
args = parser.parse_args()
base = args.out_base.resolve() if args.out_base else root / ".godot/perf_runs/cpp_collision_incremental"


def check_profile_source():
    text = (root / "scripts/entity/ship/projectile_pool.gd").read_text()
    methods = list(re.finditer(r"^func ", text, re.M))
    spans = {text[m.start() + 5:].split("(", 1)[0]: text[m.start():methods[i + 1].start() if i + 1 < len(methods) else len(text)]
             for i, m in enumerate(methods)}
    expected = json.loads((root / "scripts/test/projectile_collision_profile.json").read_text())
    for name, digest in expected.items():
        if hashlib.sha256(spans[name].encode()).hexdigest() != digest:
            raise RuntimeError("profile copy is stale: " + name)


def run(name, script, detail="0", user_args=(), candidate="script", window=False, order="script_first", targets=150, npc_backend=None):
    out = base / name
    out.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.setdefault("AUTOMATED_TEST_MUTE_AUDIO", "1")
    env.update(COMBAT_DRAW_BACKEND="native", COMBAT_SIM_DETAIL=detail,
               COMBAT_CANDIDATE_BACKEND=candidate, COMBAT_NPC_BACKEND=npc_backend or args.npc_backend, CPP_COLLISION_ORDER=order, CPP_COLLISION_TARGETS=str(targets),
               CPP_DRAW_TEST_SCRIPT="res://scripts/test/" + script + ".gd", CPP_COLLISION_OUT=str(out), CPP_DRAW_OUT=str(out))
    command = [args.godot, "--path", str(root), "--log-file", str(out / "engine.log")]
    command += (["--display-driver", "macos", "--rendering-method", "gl_compatibility", "--resolution", "2200x1200"]
                if window else ["--headless"])
    command += ["-s", "res://scripts/test/deferred_check_runner.gd"]
    if user_args:
        command += ["--"] + list(user_args) + ["--out=" + str(out)]
    sources = ["scripts/test/projectile_candidate_roster.gd", "scripts/ground/combat_roster.gd",
               "scripts/entity/ship/projectile_pool.gd", "native/combat/core/combat_candidate_index.cpp",
               "native/combat/godot/candidate/combat_candidate_query.cpp",
               "native/combat/bin/libcombat.macos.template_debug.arm64.dylib"]
    fingerprints = {name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in sources}
    (out / "command.json").write_text(json.dumps({"command": command, "detail": detail,
        "audio_mute_requested": env["AUTOMATED_TEST_MUTE_AUDIO"],
        "candidate_backend": candidate, "npc_backend": npc_backend or args.npc_backend, "source_sha256": fingerprints}, indent=2))
    print("start", name, flush=True)
    with (out / "stdout.log").open("w") as log:
        task_keys = ["AUTOMATED_TEST_MUTE_AUDIO", "COMBAT_DRAW_BACKEND", "COMBAT_SIM_DETAIL", "COMBAT_CANDIDATE_BACKEND", "COMBAT_NPC_BACKEND", "CPP_COLLISION_ORDER",
                     "CPP_COLLISION_TARGETS", "CPP_DRAW_TEST_SCRIPT", "CPP_COLLISION_OUT", "CPP_DRAW_OUT"]
        app_environment = [value for key in task_keys for value in ["--env", key + "=" + env[key]]]
        launch_command = (["open", "-n", "-W", "-a", str(Path(args.godot).parents[2])] + app_environment +
                          ["--args"] + command[1:] if window and args.launch_services else command)
        command_row = json.loads((out / "command.json").read_text())
        command_row["launch_command"] = launch_command
        (out / "command.json").write_text(json.dumps(command_row, indent=2))
        process = subprocess.Popen(launch_command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
        if window and not args.launch_services:
            for _ in range(3):
                time.sleep(0.5)
                if process.poll() is not None:
                    break
                focus_command = ["osascript", "-e", f'tell application "System Events" to set frontmost of first process whose unix id is {process.pid} to true']
                subprocess.run(focus_command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        try:
            code = process.wait(timeout=240)
        except (subprocess.TimeoutExpired, KeyboardInterrupt) as error:
            process.terminate()
            process.wait(timeout=10)
            if isinstance(error, KeyboardInterrupt):
                raise
            raise RuntimeError("check timed out: " + name) from error
    log_text = (out / "stdout.log").read_text()
    if window and args.launch_services and (out / "engine.log").exists():
        log_text += (out / "engine.log").read_text()
    if script != "space_showcase_benchmark" and script + ": OK" not in log_text:
        raise RuntimeError("missing successful check marker: " + name)
    if code or "SCRIPT ERROR" in log_text or "CombatRoster native candidate:" in log_text:
        print(log_text[-8000:])
        raise RuntimeError("check failed: " + name)
    if script == "space_showcase_benchmark":
        row = json.loads((out / "summary.json").read_text())
        if window:
            if row["env"]["combat_candidate_backend"] != candidate:
                raise RuntimeError("unexpected candidate backend: " + name)
            expected_npc = npc_backend or args.npc_backend
            if row.get("npc_native_errors", 0):
                raise RuntimeError("native NPC error: " + name)
            if expected_npc == "native" and (row["env"].get("npc_native_created", 0) <= 0 or row["env"].get("npc_script_created", 0) != 0):
                raise RuntimeError("native NPC experiment used script fallback: " + name)
            if expected_npc == "script" and row["env"].get("npc_native_created", 0) != 0:
                raise RuntimeError("script NPC experiment used native: " + name)
            if not row.get("window_run_valid", False):
                raise RuntimeError("invalid foreground window run: " + name)
            if candidate == "native" and (row["env"]["candidate_force_linear"] or row["env"].get("candidate_last_error") or
                    not row["env"]["candidate_roster_script"].endswith("combat_roster.gd")):
                raise RuntimeError("native candidate experiment used script fallback: " + name)
            print("done", name, "FPS=", row["mean_fps"], "P95=", row["p95_frame_ms"], flush=True)
        else:
            print("done", name, "sim_avg_us=", row["probe"]["timing"].get("ProjectilePool.sim", {}).get("avg_us", "probe disabled"), flush=True)
    else:
        print("done", name, flush=True)


if args.suite == "profile":
    check_profile_source()
    for repeat in range(args.runs):
        # 独立进程轮换顺序；plain 用来观察探针扰动，不混入带探针正式成绩。
        modes = ["plain", "coarse", "detail"]
        modes = modes[repeat % 3:] + modes[:repeat % 3]
        for mode in modes:
            run(f"profile/{mode}_{repeat + 1}", "space_showcase_benchmark", "1" if mode == "detail" else "0",
                ["--case=baseline", "--span=" + args.span, "--probe=0" if mode == "plain" else "--probe=1",
                 "--seed=1", "--vsync=0", "--max-fps=0"], candidate=args.profile_backend, window=args.profile_window)
elif args.suite == "checks":
    check_profile_source()
    for check in ["kinetic_projectile_check", "projectile_collision_contract_check", "batched_multimesh_aabb_check",
                  "combat_roster_check", "combat_roster_lifecycle_check", "space_showcase_check"]:
        run("checks/" + check, check, candidate="native")
elif args.suite == "smoke":
    for backend in ["auto", "native"]:
        run("smoke/" + backend + "_loadout", "ship_loadout_draw_check", candidate=backend, window=True)
elif args.suite == "interface":
    for targets in [int(value) for value in args.targets.split(",")]:
        for repeat in range(args.runs):
            run(f"interface/targets_{targets}_run_{repeat + 1}", "projectile_collision_interface_benchmark",
                order="native_first" if repeat % 2 else "script_first", targets=targets)

elif args.suite == "npc-battle":
    for repeat in range(args.runs):
        for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
            run(f"npc_battle_{args.span}/{backend}_{repeat + 1}", "space_showcase_benchmark",
                user_args=["--case=baseline", "--span=" + args.span, "--probe=0", "--seed=1", "--vsync=0", "--max-fps=0"],
                candidate="native", npc_backend=backend, window=True)
else:
    for repeat in range(args.runs):
        for backend in (["script", "native"] if repeat % 2 == 0 else ["native", "script"]):
            run(f"battle_{args.span}/{backend}_{repeat + 1}", "space_showcase_benchmark",
                user_args=["--case=baseline", "--span=" + args.span, "--probe=0", "--seed=1", "--vsync=0", "--max-fps=0"],
                candidate=backend, window=True)
