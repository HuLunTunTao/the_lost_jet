#!/usr/bin/env python3
"""下载锁定的官方绑定到忽略目录；不修改项目 Git 索引或用户 Python 环境。"""
import json
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent
lock = json.loads((root / "dependency.json").read_text())
vendor = root / "vendor"
vendor.mkdir(exist_ok=True)
(vendor / ".gdignore").touch()
destination = vendor / "godot-cpp"
if not destination.exists():
    subprocess.run(["git", "init", str(destination)], check=True)
    subprocess.run(["git", "-C", str(destination), "fetch", "--depth", "1", lock["url"], lock["commit"]], check=True)
    subprocess.run(["git", "-C", str(destination), "checkout", "--detach", "FETCH_HEAD"], check=True)
actual = subprocess.check_output(["git", "-C", str(destination), "rev-parse", "HEAD"], text=True).strip()
if actual != lock["commit"]:
    raise SystemExit("Existing godot-cpp differs from dependency.json; resolve before building")
print(actual)
