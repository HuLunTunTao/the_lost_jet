"""Run interleaved independent foreground Godot samples. An unverified library is not a release benchmark."""
import hashlib, json, os, statistics, subprocess, argparse
from pathlib import Path
p = argparse.ArgumentParser()
p.add_argument("--godot", required=True)
p.add_argument("--library", required=True, type=Path, help="release artifact actually loaded by this checkout")
p.add_argument("--out", required=True, type=Path)
p.add_argument("--interaction", action="store_true")
a = p.parse_args()
root = Path(__file__).resolve().parents[1]
a.out.mkdir(parents=True, exist_ok=True)
print("Library SHA256 (verify against loaded path independently):", hashlib.sha256(a.library.read_bytes()).hexdigest())
modes = ["static", "markers", "motion", "badges"]
samples = {m: [] for m in modes}
for n in range(3):
    for mode in modes[n:] + modes[:n]:
        env = dict(os.environ, AUTOMATED_TEST_MUTE_AUDIO="1", CPP_DRAW_TEST_SCRIPT="res://scripts/test/starmap_perf_probe.gd", STARMAP_PERF_MODE=mode, STARMAP_PERF_INTERACTION=str(int(a.interaction)))
        result = subprocess.run([a.godot, "--path", str(root), "--windowed", "--resolution", "2200x1200", "--disable-vsync", "-s", "scripts/test/deferred_check_runner.gd"], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        (a.out / f"{n}-{mode}.log").write_text(result.stdout)
        result.check_returncode()
        data = json.loads(next(line.removeprefix("STARMAP_PERF ") for line in result.stdout.splitlines() if line.startswith("STARMAP_PERF ")))
        if not data["valid"] or "SCRIPT ERROR" in result.stdout or "ERROR:" in result.stdout:
            raise RuntimeError(f"invalid foreground sample {mode}/{n}")
        samples[mode].append(data)
median = {m: {k: statistics.median(d[k] for d in runs) for k in ("fps", "p95_ms")} for m, runs in samples.items()}
(a.out / "results.json").write_text(json.dumps({"samples": samples, "median": median}, indent=2))
print(median)
