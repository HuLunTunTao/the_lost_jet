#!/usr/bin/env python3
"""在当前主机串行执行通用构建与回归；不负责远程连接或正式性能计分。"""
import argparse
import datetime
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--stages", nargs="+", choices=["bootstrap", "build", "import", "core", "godot", "window"],
                        default=["build"])
    parser.add_argument("--target", choices=["template_debug", "template_release"], default="template_debug")
    parser.add_argument("--arch", choices=["arm64", "x86_64"])
    parser.add_argument("--scons-path", default="")
    parser.add_argument("--godot", default="")
    parser.add_argument("--device-label", default="")
    parser.add_argument("--compiler", default="")
    parser.add_argument("--core-sanitizers", action="store_true")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    host = {"darwin": "macos", "win32": "windows", "linux": "linux"}.get(sys.platform)
    if host is None:
        parser.error("仅支持 macOS、Windows、Linux 宿主")
    arch = args.arch or {"arm64": "arm64", "aarch64": "arm64", "amd64": "x86_64", "x86_64": "x86_64"}.get(platform.machine().lower())
    if arch is None or (host in ["windows", "linux"] and arch != "x86_64"):
        parser.error("当前加载清单仅支持 macOS arm64/x86_64、Windows/Linux x86_64")
    stages = set(args.stages)
    if stages & {"core", "godot", "window"} and not args.device_label:
        parser.error("运行验收必须指定 --device-label；不要填入准备公开的私人设备名称")
    if stages & {"import", "godot", "window"} and not args.godot:
        parser.error("导入/引擎验收必须指定 --godot")
    if args.target == "template_release" and stages & {"import", "godot", "window"}:
        parser.error("此入口不自动交换 release/debug 加载名；release 构建与引擎验收分开执行，见 TESTING.md")
    if args.core_sanitizers and "core" not in stages:
        parser.error("--core-sanitizers 必须与 core 阶段一起使用")
    project = args.project.resolve()
    native = project / "native/combat"
    if not (native / "check.py").is_file():
        parser.error("项目缺少 native/combat/check.py")
    output = (args.output or project / ".godot/perf_runs/platform_workflow" /
              datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")).resolve()
    commands = []
    if args.godot and stages & {"import", "godot", "window"}:
        commands.append(("version", [args.godot, "--version"]))
    if "bootstrap" in stages:
        commands.append(("bootstrap", [sys.executable, str(native / "bootstrap.py")]))
    if "build" in stages:
        command = [sys.executable, str(native / "build.py"), "--label", host + "_" + args.target]
        if args.scons_path:
            command += ["--scons-path", args.scons_path]
        command += ["platform=" + host, "arch=" + arch, "target=" + args.target, "compiledb=yes"]
        commands.append(("build", command))
    if "import" in stages:
        commands.append(("import", [args.godot, "--headless", "--editor", "--import", "--path", str(project)]))
    for stage in ["core", "godot", "window"]:
        if stage not in stages:
            continue
        command = [sys.executable, str(native / "check.py"), "--checks", stage,
                   "--device-label", args.device_label, "--output", str(output / stage)]
        if stage == "core":
            if args.compiler:
                command += ["--compiler", args.compiler]
            if args.core_sanitizers:
                command += ["--sanitizers"]
        else:
            command += ["--godot", args.godot]
        commands.append((stage, command))
    if args.dry_run:
        print(json.dumps({"host": host, "arch": arch, "commands": commands}, ensure_ascii=False, indent=2))
        return 0
    output.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, AUTOMATED_TEST_MUTE_AUDIO="1")
    # 核对入口使用的后端，避免从用户 shell 继承 script 而以回退过关。
    for key in ["COMBAT_NPC_BACKEND", "COMBAT_DRAW_BACKEND", "COMBAT_CANDIDATE_BACKEND", "COMBAT_PROJECTILE_BACKEND"]:
        env[key] = "native"
    report = {"host": host, "arch": arch, "python": sys.executable, "results": [], "status": "RUNNING"}
    def save():
        (output / "workflow.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    save()
    for stage, command in commands:
        started = time.monotonic()
        try:
            result = subprocess.run(command, cwd=project, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            code, log = result.returncode, result.stdout.decode("utf-8", errors="replace")
        except OSError as exc:
            code, log = 1, str(exc)
        (output / (stage + ".log")).write_text(log, encoding="utf-8")
        if stage == "version" and not log.strip().startswith("4.7.2."):
            code = 1
        if stage == "import" and any(marker in log for marker in ["SCRIPT ERROR:", "ERROR:"]):
            code = 1
        report["results"].append({"stage": stage, "command": command, "exit": code,
                                  "seconds": time.monotonic() - started})
        save()
        print(stage, code, flush=True)
        if code:
            report["status"] = "FAILED_OR_INCOMPLETE"
            save()
            print(log[-12000:])
            return 1
    report["status"] = "COMPLETED"
    save()
    print(output / "workflow.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
