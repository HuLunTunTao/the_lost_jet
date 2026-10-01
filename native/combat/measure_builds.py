#!/usr/bin/env python3
"""重复测量依赖冷构建与增量构建；源文件只加注释，结束后恢复并重建。"""
import argparse
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("--runs", type=int, default=3)
args = parser.parse_args()
options = ["platform=macos", "arch=arm64", "target=template_debug", "compiledb=yes"]


def build(label, extra=()):
    subprocess.run([sys.executable, str(root / "build.py"), "--label", label] + options + list(extra), check=True)


for repeat in range(args.runs):
    build(f"measure_clean_{repeat + 1}", ["--clean"])
    build(f"measure_cold_{repeat + 1}")
for repeat in range(args.runs):
    build(f"measure_noop_{repeat + 1}")
for filename, category in [("core/projectile_draw.cpp", "cpp"), ("core/projectile_draw.h", "header")]:
    path = root / filename
    original = path.read_bytes()
    try:
        for repeat in range(args.runs):
            path.write_bytes(original + f"\n// 编译耗时测量：{category} {repeat + 1}\n".encode())
            build(f"measure_{category}_{repeat + 1}")
    finally:
        path.write_bytes(original)
        build(f"measure_{category}_restore")
