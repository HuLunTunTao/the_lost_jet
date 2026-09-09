# Space Showcase 性能测评

当前唯一有效的测评协议。成绩与优化原则见 [`roster_review.md`](roster_review.md)；历史报告见 [`../archive/`](../archive/README.md)。

## 场景

`res://scene/test/space_showcase_test.tscn`（`scripts/test/space_showcase_test.gd`）

- 三阵营混战，无玩家机，`ObserverCamera` 观察
- 初始 **150 舰**（48 战机 + 2 巡洋 × 3 队）、**6 空间站**、**72 炮塔**
- **REPLACE** 增援（舰毁后 0.5s 原地同型补员），`guards_per_team=0`

**不能**靠减单位、停火、降 AI 频率、降内部分辨率或停增援来刷正式成绩。隔离 case 只用于定位瓶颈。

## 工具链

| 文件 | 作用 |
|------|------|
| `scripts/test/space_showcase_benchmark.gd` | 主 benchmark（v3） |
| `scripts/test/space_showcase_bench_config.gd` | case / span 定义；未知参数退出码 2 |
| `scripts/test/run_space_showcase_bench.sh` | macOS/Linux 串行多次独立进程 |
| `scripts/test/win/run_case.sh` | **Windows**：bash 启 Godot + 系统监控 |
| `scripts/test/win/bench_monitor.ps1` | **Windows**：CPU/内存/GPU 计数器（纯 ASCII） |
| `scripts/test/combat_bench_hooks.gd` | 隔离开关、固定舰数等 hook |

每个 case **必须单独起一个 Godot 进程**。原始 CSV/JSON 写在 `.godot/perf_runs/`（不要提交 git）。

## 正式成绩 vs 诊断

### 正式（过线用）

- 真实**前台**窗口，GL Compatibility
- 视口 / content scale / render target：**2200×1200**
- `--vsync=0`、`--max-fps=0`
- **`--probe=0`**（探针有额外开销）
- 音频用 **CoreAudio**（macOS）或 Windows 上 benchmark 常用 **`Dummy`** 隔离音频；正式过线若需真实音频单独注明
- `window_run_valid=true`：`unfocused_frames=0` 且 `zero_draw_frames=0`  
  失焦或整段 0 draw call → **FPS 作废**

### 诊断（不过线）

| 方式 | 用途 |
|------|------|
| headless | CPU/脚本趋势；不画激光/粒子/行星，不能当 GPU 正式成绩 |
| `--probe=1` | CPU 归因（`PerfProbe`）；父子探针不能相加 |
| 隔离 case | 定位瓶颈，不能当正式通过 |

隔离语义：`hide` 只隐藏；`stop_script` 停处理并隐藏；`stop_fire` 仍移动/思考只禁开火；`stop_collision` / `stop_physics` 进一步拆物理。

## 指标

- **平均 FPS** = `采样帧数 / 采样墙钟秒`（不要对逐帧 FPS 再取平均）
- 同时报 P95 / P99 / max 帧时，以及超过 16.67 ms、33.33 ms 的帧数
- 长测另报峰值活舰/弹体，以及每 **15 秒**一桶的后期趋势
- 正式数字：同一配置 **3 次串行独立进程的中位数**

### 过线目标

- 平均 FPS **> 100**
- P95 帧时 **≤ 10 ms**
- 仅平均达标、P95 或长测未达标 → 标为**部分达标**

增援无上限；长测不能承诺固定帧率，但必须报告后期压力。

## 时长（span）

| span | 预热 | 采样 | 用途 |
|------|------|------|------|
| `short` | 2s | 8s | 快速回归 |
| `medium` | 8s | 20s | 中等窗口 A/B |
| `stress60` | 5s | 60s | 高压（如 `npcs_200`） |
| `long` | 10s | 170s | 约 3 分钟正式长测 |
| `endurance` | 10s | 590s | 约 10 分钟耐久 |
| `marathon_short` | 10s | 180s | 长跑记录短验（3 分钟） |
| `marathon` | 60s | 25200s | 7 小时长跑 + 流式 CSV |

`marathon` / `marathon_short` 启用 `MarathonRecorder`：输出目录下 `perf_frames.csv`、`perf_agg.csv`、`units.csv`、`buckets.csv`、`events.csv`、`unit_registry.jsonl`、`config.json`；不写全量 `samples.csv`。

## 常用 case

- **正式验收**：`baseline`
- **规模**：`npcs_72`、`npcs_150`、`npcs_200` …
- **炮塔**：`turrets_0` / `12` / `24` / `48`、`turrets_no_fire`
- **视觉**：`hide_celestial`、`hide_background`、`hide_npc_ships`
- **名册**：`roster_linear`、`roster_spatial`、`roster_spatial_no_cache`
- **停火**：`npc_no_fire`、`all_no_fire`

完整列表：`scripts/test/space_showcase_bench_config.gd`。

## 怎么跑

引擎参数（分辨率、`--rendering-method` 等）写在 `-s` **前面**；`--case` 等写在 `--` **后面**。

```bash
GODOT=/Applications/Godot/Godot.app/Contents/MacOS/Godot

# 诊断：headless CPU（非正式过线）
scripts/test/run_space_showcase_bench.sh --case=baseline --span=short --runs=1 --probe=0

# 正式窗口短测（示例；包装脚本默认 headless，窗口需直接调引擎）
"$GODOT" --display-driver macos --resolution 2200x1200 --rendering-method gl_compatibility \
  --path . -s res://scripts/test/space_showcase_benchmark.gd -- \
  --case=baseline --span=short --probe=0 --seed=1 --vsync=0 --max-fps=0 \
  --out=.godot/perf_runs/manual_short
```

窗口测前置**游戏进程 PID**（macOS：`set frontmost` 含 `space_showcase_benchmark.gd` 的子进程），不要 `activate` 编辑器。Windows 见下文。

## Windows 怎么跑

工具在 `scripts/test/win/`：`run_case.sh`（驱动）+ `bench_monitor.ps1`（系统监控，**纯 ASCII**，勿加中文注释）。

### 前置

- Godot **4.7.2** win64 official，GL Compatibility；项目 `project.godot` 视口 2200×1200。
- 需要 **Git Bash**（或 WSL bash）+ PowerShell 5.1+。
- 设置环境变量（示例路径按本机改）：

```bash
export GODOT='C:/path/to/Godot.exe'
export GODOT_PROC_NAME='Godot_v4.7.2-stable_win64'   # 可选，默认即此名
```

### 为什么不用 PowerShell 直启 Godot

本机实测 PS 5.1 `Start-Process` / `.NET` 直启会**重拼命令行**（损坏裸 `--` 前的参数）或**管道阻塞**挂起。**必须用 bash 后台启动 + 文件重定向**：

```bash
"$GODOT" ... > godot_stdout.log 2> godot_stderr.log &
```

bash 的 `$!` 是 Cygwin PID，不是 Win32 PID；监控脚本会按 `-ProcessName` 回退解析真实 Godot 进程。

### 推荐流程

1. **插 AC**（电池供电跑间噪声大）；关其它重负载；可选先采空闲基线。
2. **Phase A 门禁**（headless，不挂监控）：`godot --headless --path . --script res://scripts/test/space_showcase_check.gd` 等 check，全部 `OK`。
3. **Phase B headless 诊断**：`bash scripts/test/win/run_case.sh headless baseline short`（2s+8s，监控 `-GpuEvery 0`，避免监控拖慢 CPU 测量）。
4. **Phase C 窗口正式/隔离**：`bash scripts/test/win/run_case.sh window baseline medium`（8s+20s，`--vsync=0 --max-fps=0`）。**全程前台、勿动鼠标/不切焦点**；校验 `summary.json` 里 `window_run_valid=true`。

```bash
# headless 隔离 / 规模
bash scripts/test/win/run_case.sh headless npc_no_fire short
bash scripts/test/win/run_case.sh headless npcs_200 short

# 窗口 A/B（同热态连续跑，对比 delta）
bash scripts/test/win/run_case.sh window hide_celestial medium

# 空闲基线 ~8s
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test/win/bench_monitor.ps1 \
  -ProcessId 0 -MaxSamples 8 -IntervalSec 1 -GpuEvery 0 -OutCsv .godot/perf_runs_win/idle.csv
```

### 产出目录

`.godot/perf_runs_win/<mode>_<case>_<span>_<stamp>/`：

| 文件 | 来源 |
|------|------|
| `summary.json` / `samples.csv` / `env.json` | Godot benchmark |
| `monitor.csv` / `monitor.csv.summary.json` | `bench_monitor.ps1` |
| `godot_stdout.log` / `godot_stderr.log` | 驱动重定向 |

### Windows 判读注意

- 帧级信号看 benchmark 的 `mean_fps`、`p95_frame_ms`、`avg_process_ms`；`monitor.csv` 的 1 Hz `godot_cpu_pct` 只作环境上下文。
- **headless 与窗口帧时不可直接比**（Dummy 渲染器 vs 真实 GL）。
- 对比多个 run 时看 `monitor.csv` 的 **`cpu_perf_pct`**（频率相对标称%）：只比接近时刻、频率相近的 run。
- headless 退出时 Dummy RID / ObjectDB 泄漏日志可忽略（`exitcode=0` 即可）。
- `turrets_48` 语义是炮塔目标 **48**（低于场景峰值 ~69），是**减配**不是加压。

更完整的本机实测记录（Ryzen 6600H + Radeon 660M，2026-09-08）见 [`windows_baseline.md`](windows_baseline.md)。

## 输出

`--out` 目录含 `summary.json`、`env.json`（含 git revision）、`samples.csv`；窗口模式另有 `sample_start.png` / `sample_end.png`。stdout 行：`summary case=... mean_fps=... p95=...`。

## 改代码时的附带验收

- 战斗/HUD/武器：F6 `scene/test/ship_loadout_test.tscn`
- 综合场景：`space_showcase_check.gd` 等现有 check
- `Ground` 子类 `_process` 必须 `super._process(delta)`，否则池弹不 tick
