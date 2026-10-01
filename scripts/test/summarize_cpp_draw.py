#!/usr/bin/env python3
"""汇总独立进程中位数；原始数据留 .godot，分析材料存 AGENTS/plan。"""
import argparse
import json
from pathlib import Path
import statistics

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--input", default=".godot/perf_runs/cpp_draw")
parser.add_argument("--output", default="AGENTS/plan/cpp_draw_results")
parser.add_argument("--plot", action="store_true")
args = parser.parse_args()
base = root / args.input
destination = root / args.output
destination.parent.mkdir(parents=True, exist_ok=True)
result = {"raw_directory": str(base), "builds": {}, "micro": [], "scale": [], "battle": {}, "diagnostic": {}}


def median_rows(paths):
    rows = [json.loads(path.read_text()) for path in paths]
    for row in rows:
        if not row.get("window_run_valid", False):
            raise RuntimeError("invalid window run")
    return {"runs": len(rows), "fps": statistics.median(row["mean_fps"] for row in rows),
            "p95_ms": statistics.median(row["p95_frame_ms"] for row in rows),
            "fps_runs": [row["mean_fps"] for row in rows],
            "p95_runs": [row["p95_frame_ms"] for row in rows]}


timings = [json.loads(line) for line in (base / "builds/timings.jsonl").read_text().splitlines()]
for category in ["cold", "noop", "cpp", "header"]:
    samples = [row["seconds"] for row in timings if row["label"].startswith("measure_" + category + "_")
               and "restore" not in row["label"] and row["exit_code"] == 0]
    if samples:
        result["builds"][category] = {"median_s": statistics.median(samples), "samples_s": samples}
micro = {backend: [json.loads(path.read_text()) for path in sorted((base / "micro").glob(backend + "_*/summary.json"))]
         for backend in ["script", "native"]}
if all(micro.values()):
    for index, item in enumerate(micro["script"][0]["rows"]):
        values = {backend: statistics.median(run["rows"][index]["median_us"] for run in micro[backend]) for backend in micro}
        result["micro"].append({"count": item["count"], "capacity": item["capacity"], **values,
                                "speedup": values["script"] / values["native"]})
for count in [128, 512, 2048, 8192]:
    for mode in ["draw", "full"]:
        pair = {}
        for backend in ["script", "native"]:
            paths = sorted((base / "scale").glob(f"{mode}_{count}_{backend}_*/summary.json"))
            if paths:
                for path in paths:
                    row = json.loads(path.read_text())
                    if row["live"] != count or row["visible"] != min(count, row["capacity"]):
                        raise RuntimeError("scale workload differs: " + str(path))
                pair[backend] = median_rows(paths)
        if len(pair) == 2:
            result["scale"].append({"count": count, "visible": min(count, 2048), "mode": mode, **pair,
                                    "gain_pct": (pair["native"]["fps"] / pair["script"]["fps"] - 1) * 100})
for span in ["baseline", "medium", "long"]:
    pair = {}
    for backend in ["script", "native"]:
        paths = sorted((base / span).glob(backend + "_*/summary.json"))
        if paths:
            pair[backend] = median_rows(paths)
    if len(pair) == 2:
        result["battle"][span] = {**pair, "gain_pct": (pair["native"]["fps"] / pair["script"]["fps"] - 1) * 100}
for backend in ["script", "native"]:
    path = base / "probe" / (backend + "_1") / "summary.json"
    if path.exists():
        result["diagnostic"][backend] = json.loads(path.read_text())["probe"]["timing"]
destination.with_suffix(".json").write_text(json.dumps(result, indent=2))
lines = ["# C++ 弹体绘制迁移实测", "", "原始数据：`" + str(base) + "`。下表为独立进程中位数，长测如只有一跑则是单次结果。", "",
         "## 构建时长", "", "| 类型 | 秒 | 三次样本 |", "|---|---:|---|"]
for category, row in result["builds"].items():
    lines.append(f"| {category} | {row['median_s']:.3f} | {', '.join(f'{s:.3f}' for s in row['samples_s'])} |")
lines += ["", "## 构建微测（含跨语言调用与结果传递）", "", "| 实例数 | 脚本 µs | C++ µs | 倍数 |", "|---:|---:|---:|---:|"]
for row in result["micro"]:
    lines.append(f"| {row['count']} | {row['script']:.2f} | {row['native']:.2f} | {row['speedup']:.2f} |")
lines += ["", "## 规模诊断（独立场景，不代表正式成绩）", "", "| 模式 | 模拟/输入弹数 | 显示弹数 | 脚本 FPS | C++ FPS | Δ | 脚本/C++ P95 ms |", "|---|---:|---:|---:|---:|---:|---|"]
for row in result["scale"]:
    lines.append(f"| {row['mode']} | {row['count']} | {row['visible']} | {row['script']['fps']:.2f} | {row['native']['fps']:.2f} | {row['gain_pct']:+.2f}% | {row['script']['p95_ms']:.2f} / {row['native']['p95_ms']:.2f} |")
lines += ["", "## 正式战场 A/B", "", "| 档位 | 每侧进程数 | 脚本 FPS | C++ FPS | Δ | 脚本/C++ P95 ms |", "|---|---:|---:|---:|---:|---|"]
for span, row in result["battle"].items():
    lines.append(f"| {span} | {row['script']['runs']} / {row['native']['runs']} | {row['script']['fps']:.2f} | {row['native']['fps']:.2f} | {row['gain_pct']:+.2f}% | {row['script']['p95_ms']:.2f} / {row['native']['p95_ms']:.2f} |")
lines += ["", "## Headless 探针诊断（单次，不能作正式成绩）", "", "| 桶 | 脚本平均 µs | C++ 平均 µs |", "|---|---:|---:|"]
for key in ["ProjectilePool.draw_build", "ProjectilePool.draw_submit", "ProjectilePool.upload", "ProjectilePool.sim"]:
    if all(key in result["diagnostic"].get(backend, {}) for backend in ["script", "native"]):
        lines.append(f"| {key} | {result['diagnostic']['script'][key]['avg_us']:.2f} | {result['diagnostic']['native'][key]['avg_us']:.2f} |")
lines += ["", "## 长测单次：峰值与 15 秒桶", "", "桶从采样开始计，最后一桶不足 15 秒。", ""]
for backend in ["script", "native"]:
    path = base / "long" / (backend + "_1") / "summary.json"
    if path.exists():
        row = json.loads(path.read_text())
        peaks = row["probe"]["peaks"]
        lines += [f"### {backend}", "", f"峰值舰数 {peaks['ships']:.0f}、弹体 {peaks['projectile.live']:.0f}（动能 {peaks['kinetics']:.0f}）；退出清理前/后对象数 {row['objects_before_free']:.0f}/{row['objects_after_free']:.0f}。对象计数不是进程内存或泄漏证明。", "",
                  "| 起始秒 | 平均帧时 ms | P95 ms |", "|---:|---:|---:|"]
        for bucket in row["timeline"]:
            lines.append(f"| {bucket['bucket_start_s']} | {bucket['avg_frame_ms']:.3f} | {bucket['p95_frame_ms']:.3f} |")
        lines.append("")
destination.with_suffix(".md").write_text("\n".join(lines) + "\n")
print(json.dumps({"report": str(destination.with_suffix(".md")), "builds": result["builds"], "battle": result["battle"]}, indent=2))
if args.plot:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, axes = plt.subplots(1, 3, figsize=(13, 4.2))
    for backend, label, color in [("script", "GDScript", "#9c593b"), ("native", "C++", "#24666a")]:
        data = [row for row in result["micro"] if row["count"] > 0]
        axes[0].plot([r["count"] for r in data], [r[backend] for r in data], "o-", label=label, color=color)
        for index, mode in [(1, "draw"), (2, "full")]:
            data = [row for row in result["scale"] if row["mode"] == mode]
            axes[index].plot([r["count"] for r in data], [r[backend]["fps"] for r in data], "o-", label=label, color=color)
    for axis, title in zip(axes, ["Draw construction (bridge included)", "Draw + GL submission", "Original simulation + draw"]):
        axis.set_xscale("log", base=2)
        axis.set_xlabel("Projectile / instance count")
        axis.set_title(title, fontsize=11)
        axis.axvline(2048, color="#777777", linestyle="--", alpha=0.65)
        axis.grid(alpha=0.2)
        axis.legend(frameon=False)
    axes[0].set_yscale("log")
    axes[0].set_ylabel("Microseconds per build")
    axes[1].set_ylabel("FPS")
    axes[2].set_ylabel("FPS")
    fig.text(0.5, 0.015, "Dashed line: production draw capacity 2048. Microbenchmark raises capacity beyond this; scale scene does not.", ha="center", fontsize=9)
    fig.tight_layout(rect=(0, 0.045, 1, 1))
    fig.savefig(destination.with_suffix(".png"), dpi=160)
