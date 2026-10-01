#!/usr/bin/env python3
"""汇总第二项迁移试点：诊断、接口实测、有效窗口 A/B 分开呈现。"""
import json
from pathlib import Path
import statistics

root = Path(__file__).resolve().parents[2]
base = root / ".godot/perf_runs/cpp_collision_v2"
dest = root / "AGENTS/plan/cpp_collision_results"
dest.parent.mkdir(parents=True, exist_ok=True)
result = {"raw_directory": str(base), "profile": {}, "interface": [], "battle": {}, "builds": {}}
for line in (root / ".godot/perf_runs/cpp_draw/builds/timings.jsonl").read_text().splitlines():
    row = json.loads(line)
    if row["label"] in ["candidate_query_debug", "candidate_query_release", "candidate_query_ios"] and row["exit_code"] == 0:
        result["builds"][row["label"]] = row["seconds"]
for mode in ["coarse", "detail"]:
    rows = [json.loads(p.read_text()) for p in sorted((base / "profile").glob(mode + "_*/summary.json"))]
    if not rows:
        continue
    result["profile"][mode] = {"runs": len(rows), "sim_us": statistics.median(
        r["probe"]["timing"]["ProjectilePool.sim"]["avg_us"] for r in rows)}
    if mode == "detail":
        keys = set().union(*(r["probe"]["timing"] for r in rows))
        result["profile"][mode]["buckets_us_per_tick"] = {
            k: statistics.median(r["probe"]["timing"].get(k, {"sum_us": 0})["sum_us"] /
                                 r["probe"]["timing"]["ProjectilePool.sim"]["n"] for r in rows)
            for k in sorted(keys) if k.startswith("ProjectilePool.")}
runs = [json.loads(p.read_text()) for p in sorted((base / "interface").glob("*/summary.json"))]
if runs:
    for i, entry in enumerate(runs[0]["rows"]):
        samples = [r["rows"][i] for r in runs]
        if any((r["queries"], r["scenario"], r["targets"]) != (entry["queries"], entry["scenario"], entry["targets"])
               or r["script"]["checksum"] != r["native"]["checksum"] for r in samples):
            raise RuntimeError("interface workload mismatch")
        result["interface"].append({"queries": entry["queries"], "scenario": entry["scenario"],
            "script_us": statistics.median(r["script"]["median_us_per_query"] for r in samples),
            "native_us": statistics.median(r["native"]["median_us_per_query"] for r in samples),
            "native_diagnostic": [r["native"]["diagnostic"] for r in samples],
            "native_initial_snapshot": [r["native"]["initial_snapshot"] for r in samples]})
for span in ["short", "medium"]:
    pair = {}
    for backend in ["script", "native"]:
        paths = sorted((base / ("battle_" + span)).glob(backend + "_*/summary.json"))
        rows = [json.loads(p.read_text()) for p in paths]
        if not rows:
            continue
        if any(not r["window_run_valid"] or r["env"]["combat_draw_backend"] != "native" or
               r["env"]["combat_candidate_backend"] != backend for r in rows):
            raise RuntimeError("invalid battle/backend result")
        pair[backend] = {"runs": len(rows), "fps": statistics.median(r["mean_fps"] for r in rows),
                        "p95_ms": statistics.median(r["p95_frame_ms"] for r in rows),
                        "fps_samples": [r["mean_fps"] for r in rows],
                        "p95_samples": [r["p95_frame_ms"] for r in rows]}
    if len(pair) == 2:
        result["battle"][span] = {**pair, "gain_pct": (pair["native"]["fps"] / pair["script"]["fps"] - 1) * 100}
dest.with_suffix(".json").write_text(json.dumps(result, indent=2))
lines = ["# 动能弹候选查询试点数据", "", "原始数据：`" + str(base) + "`。原型仅在明确指定的实验场景启用。", "",
         "## 探针开销与阶段定位", "", "全部为 headless probe=1；细分探针副本由方法哈希守卫，生产 ProjectilePool 未改。", "",
         "| 模式 | 进程数 | 平均 sim / tick 的进程中位数 µs |", "|---|---:|---:|"]
for mode, row in result["profile"].items():
    lines.append(f"| {mode} | {row['runs']} | {row['sim_us']:.2f} |")
lines += ["", "细分桶的累计耗时除以 sim 调用数，再取进程中位数；不把父子桶相加，不当成无探针真实成本。", "",
          "| 桶 | µs / tick |", "|---|---:|"]
for key, value in result["profile"].get("detail", {}).get("buckets_us_per_tick", {}).items():
    lines.append(f"| {key} | {value:.2f} |")
lines += ["", "## 候选接口：包括维护与对象解析", "", "固定 150 个真实 Combatant；每进程取 5 个预热后块中位数，再取 3 进程中位数。细分计时另跑，不混入以下墙钟。", "",
          "| 每块查询数 | 场景 | 脚本 µs / query | 原型 µs / query |", "|---:|---|---:|---:|"]
for row in result["interface"]:
    lines.append(f"| {row['queries']} | {row['scenario']} | {row['script_us']:.2f} | {row['native_us']:.2f} |")
lines += ["", "static 复用快照；frame_cells 每块全部单位跨格移动并显式标脏，包含重分桶和快照重建；per_query_team 每次查询前改变一单位队伍，压力测试失效成本。", "",
          "## 正式条件下的实验 A/B", "", "双方绘制后端均 native，仅替换候选查询；probe=0、前台 GL、2200×1200、CoreAudio、vsync=0、max-fps=0。", "",
          "| 档位 | 每侧进程数 | 脚本 FPS | 原型 FPS | Δ | 脚本 / 原型 P95 ms |", "|---|---:|---:|---:|---:|---|"]
for span, row in result["battle"].items():
    lines.append(f"| {span} | {row['script']['runs']} / {row['native']['runs']} | {row['script']['fps']:.2f} | {row['native']['fps']:.2f} | {row['gain_pct']:+.2f}% | {row['script']['p95_ms']:.2f} / {row['native']['p95_ms']:.2f} |")
lines += ["", "## 本次内核构建", "", "单次增量墙钟时间，已有裁剪绑定缓存；包含扫描、编译与链接/归档，不是冷构建中位数。", "",
          "| 目标 | 秒 |", "|---|---:|"]
for label, seconds in result["builds"].items():
    lines.append(f"| {label} | {seconds:.3f} |")
dest.with_suffix(".md").write_text("\n".join(lines) + "\n")
print(json.dumps({"report": str(dest.with_suffix(".md")), "battle": result["battle"]}, indent=2))
