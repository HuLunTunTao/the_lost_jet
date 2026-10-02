#!/usr/bin/env python3
"""分别汇总接口诊断与有效窗口成绩，报告只写入 AGENTS。"""
import argparse
import json
from pathlib import Path
import statistics

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--base", default=".godot/perf_runs/cpp_collision_incremental")
parser.add_argument("--report", default="AGENTS/plan/cpp_candidate_incremental_results")
parser.add_argument("--build-device", default="")
args = parser.parse_args()
base = root / args.base
dest = root / args.report
if not dest.resolve().is_relative_to((root / "AGENTS").resolve()):
    raise ValueError("agent report must be inside AGENTS")
dest.parent.mkdir(parents=True, exist_ok=True)
result = {"raw_directory": str(base), "profile": {}, "interface": [], "battle": {}, "builds": {}}
labels = ["candidate_incremental_debug_final", "candidate_incremental_release_final", "candidate_incremental_ios_final"]
timings = root / ".godot/perf_runs/cpp_draw/builds/timings.jsonl"
if timings.exists():
    for line in timings.read_text().splitlines():
        row = json.loads(line)
        if row["label"] in labels and row["exit_code"] == 0:
            result["builds"][row["label"]] = row["seconds"]
for mode in ["coarse", "detail"]:
    rows = [json.loads(p.read_text()) for p in sorted((base / "profile").glob(mode + "_*/summary.json"))]
    if rows:
        result["profile"][mode] = {"runs": len(rows), "sim_us": statistics.median(
            r["probe"]["timing"]["ProjectilePool.sim"]["avg_us"] for r in rows)}
        if mode == "detail":
            keys = set().union(*(r["probe"]["timing"] for r in rows))
            result["profile"][mode]["buckets_us_per_tick"] = {
                k: statistics.median(r["probe"]["timing"].get(k, {"sum_us": 0})["sum_us"] /
                    r["probe"]["timing"]["ProjectilePool.sim"]["n"] for r in rows)
                for k in sorted(keys) if k.startswith("ProjectilePool.")}
device_path = base / "device.json"
if device_path.exists():
    result["device"] = json.loads(device_path.read_text())
comparison_device = None
groups = {}
pattern = "targets_*/summary.json" if base.name == "cpp_collision_incremental" else "*/summary.json"
for path in sorted((base / "interface").glob(pattern)):
    for entry in json.loads(path.read_text())["rows"]:
        key = (entry["targets"], entry["queries"], entry["scenario"])
        if entry["script"]["checksum"] != entry["native"]["checksum"]:
            raise RuntimeError("interface workload mismatch: " + str(path))
        groups.setdefault(key, []).append(entry)
for (targets, queries, scenario), samples in sorted(groups.items()):
    result["interface"].append({"targets": targets, "queries": queries, "scenario": scenario, "runs": len(samples),
        "script_us": statistics.median(r["script"]["median_us_per_query"] for r in samples),
        "native_us": statistics.median(r["native"]["median_us_per_query"] for r in samples),
        "native_diagnostic": [r["native"]["diagnostic"] for r in samples],
        "native_initial_snapshot": [r["native"]["initial_snapshot"] for r in samples]})
for span in ["short", "medium", "long"]:
    pair = {}
    for backend in ["script", "native"]:
        paths = sorted((base / ("battle_" + span)).glob(backend + "_*/summary.json"))
        rows = [json.loads(p.read_text()) for p in paths]
        if not rows:
            continue
        for row in rows:
            environment = row["env"]
            identity = (environment["processor"], environment["video_adapter"], environment["renderer"], environment["engine"]["string"])
            if comparison_device is not None and identity != comparison_device:
                raise RuntimeError("cross-device or configuration comparison is forbidden")
            comparison_device = identity
        if any(not r["window_run_valid"] or r["env"]["combat_draw_backend"] != "native" or
               r["env"]["combat_candidate_backend"] != backend or r["env"].get("candidate_last_error") or
               r["env"].get("candidate_force_linear") for r in rows):
            raise RuntimeError("invalid battle/backend result")
        pair[backend] = {"runs": len(rows), "fps": statistics.median(r["mean_fps"] for r in rows),
            "p95_ms": statistics.median(r["p95_frame_ms"] for r in rows),
            "fps_samples": [r["mean_fps"] for r in rows], "p95_samples": [r["p95_frame_ms"] for r in rows],
            "peaks": [r["probe"]["peaks"] for r in rows], "timeline": [r["timeline"] for r in rows]}
    if len(pair) == 2:
        result["battle"][span] = {**pair, "gain_pct": (pair["native"]["fps"] / pair["script"]["fps"] - 1) * 100}
result["comparison_device"] = comparison_device
result["build_device"] = args.build_device or "not recorded in historical build logs"
dest.with_suffix(".json").write_text(json.dumps(result, indent=2))
lines = ["# 动能弹增量候选查询数据", "", f"原始数据：`{base}`。脚本与 C++ 共用正式 CombatRoster，绘制后端均 native。", "",
    "## 接口微测", "", "每进程取 5 个预热后批次中位数，再取独立进程中位数。墙钟包含索引维护、查询、对象解析和存活检查；细分计时另跑。", "",
    "| 目标数 | 查询数/批 | 场景 | 进程数 | 脚本 µs/query | C++ µs/query |", "|---:|---:|---|---:|---:|---:|"]
for r in result["interface"]:
    lines.append(f"| {r['targets']} | {r['queries']} | {r['scenario']} | {r['runs']} | {r['script_us']:.2f} | {r['native_us']:.2f} |")
lines += ["", "static 复用索引；frame_cells 每批全体跨格移动并显式标脏；per_query_team 每次查询前换队，原桶的移除/追加顺序仍保留。", "",
    "## 正式窗口 A/B", "", "前台 GL、2200×1200、CoreAudio、probe=0、vsync=0、max-fps=0。保持150舰、6站、72炮台与无限资源、REPLACE增援。", "",
    "| 档位 | 脚本/C++进程数 | 脚本 FPS | C++ FPS | 提升 | 脚本/C++ P95 ms |", "|---|---|---:|---:|---:|---|"]
for span, r in result["battle"].items():
    lines.append(f"| {span} | {r['script']['runs']} / {r['native']['runs']} | {r['script']['fps']:.2f} | {r['native']['fps']:.2f} | {r['gain_pct']:+.2f}% | {r['script']['p95_ms']:.2f} / {r['native']['p95_ms']:.2f} |")
if "long" in result["battle"]:
    lines += ["", "## 长测峰值与 15 秒桶", "", "峰值每15帧采样，未必覆盖帧间瞬时最高值；各进程明细和完整15秒桶见JSON。", "",
        "| 后端 | 进程 | 峰值舰 | 峰值动能弹 | 峰值导弹 | 最后完整15秒桶 FPS估计 |", "|---|---:|---:|---:|---:|---:|"]
    for backend in ["script", "native"]:
        for i, peaks in enumerate(result["battle"]["long"][backend]["peaks"]):
            buckets = result["battle"]["long"][backend]["timeline"][i]
            final = buckets[-2] if len(buckets) > 1 else buckets[-1]
            lines.append(f"| {backend} | {i+1} | {peaks.get('ships',0):.0f} | {peaks.get('kinetics',0):.0f} | {peaks.get('missiles',0):.0f} | {1000/final['avg_frame_ms']:.2f} |")
lines += ["", "## 本机编译时长（与远程性能分开）", "", f"编译设备：{result['build_device']}。编译日志与性能采样设备分别记录，不把传送来的库视为测试设备本地编译。单次增量墙钟时间，已有裁剪绑定缓存；包含扫描、编译和链接/归档，非冷构建中位数。", "", "| 目标 | 秒 |", "|---|---:|"]
for label, seconds in result["builds"].items():
    lines.append(f"| {label} | {seconds:.3f} |")
dest.with_suffix(".md").write_text("\n".join(lines) + "\n")
print(json.dumps({"report": str(dest.with_suffix(".md")), "battle": {span: {"gain_pct": row["gain_pct"]} for span, row in result["battle"].items()}}, indent=2))
