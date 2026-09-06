# `space_showcase_test.tscn` 性能基线

日期：2026-09-06  
环境：Godot 4.7.2 stable，macOS，GL Compatibility，headless，单独进程运行每个 case。

## 场景组成

- 全屏 `SpaceBackground` 星空 shader
- `SpacePlanet` 行星 shader + `SpaceStar` 恒星 shader
- `SpaceStation`：空间站本体、12 个炮塔、碰撞体和传送门 shader
- 玩家舰、6 艘普通 NPC 舰、1 艘巡洋舰
- 玩家 HUD、观察相机

## 基准方法

基准脚本：[`space_showcase_benchmark.gd`](../../scripts/test/space_showcase_benchmark.gd)

每个 case 都重新启动 Godot 进程，加载完整场景，预热 60 帧，再采样 180 帧。采集 `TIME_PROCESS`、`TIME_PHYSICS_PROCESS`、`TIME_NAVIGATION_PROCESS`、活动 2D 物理对象、对象/节点数量、rendered objects、primitives 和 draw calls，并计算 frame/process/physics/draw calls 的 P95。运行方式：

```text
/Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --path . --script res://scripts/test/space_showcase_benchmark.gd -- 0
```

参数 `0..5` 对应脚本中的 case 顺序。不要把多个 case 合并到一个进程比较，场景释放和资源缓存会污染对象/物理计数。

## 推荐的完整测试矩阵

### A. CPU / 物理层（headless）

目标是回答“脚本、节点和物理系统谁在耗时”。

1. 固定 60 秒测试时长，前 10 秒预热，后 50 秒采样；每个 case 独立进程运行 3 次，取中位数。
2. 场景维度：完整场景、0/6/12/24/48 艘 NPC、0/6/12/24/48 个炮塔、禁用 HUD、禁用特效。
3. 记录每帧 `TIME_PROCESS`、`TIME_PHYSICS_PROCESS`、`TIME_NAVIGATION_PROCESS`、对象数、节点数、活动碰撞体数。
4. 在 `Ship`、`NpcPilot.poll_command`、`NpcPerception.update`、`StationTurret._nearest_enemy`、`WeaponSlot.try_fire` 加可编译关闭的累计计时器，输出每帧平均值、P95 和调用次数。
5. 重点观察曲线斜率：如果炮塔数量翻倍导致物理耗时近似翻倍，就是应优先做共享目标缓存/降频查询的证据；如果 NPC 数量翻倍导致脚本耗时超线性，则检查组遍历和分配。

### B. GPU / 2D 渲染层（真实窗口）

目标是回答“shader、填充率、过度绘制和 draw calls 谁在耗时”。必须运行非 headless：

```text
/Applications/Godot/Godot.app/Contents/MacOS/Godot --path . --resolution 1280x720 --script res://scripts/test/space_showcase_benchmark.gd -- 0
```

实际使用时应关闭编辑器的额外面板，并在固定窗口大小下运行。`--resolution` 是 Godot 的窗口参数，应放在 `--script` 之前；脚本 case 参数放在 `--` 之后。测试矩阵：

| 组别 | 变量 |
|---|---|
| 分辨率 | 1280×720、1920×1080、2560×1440 |
| 缩放 | 相机 zoom 0.42、0.75、1.0 |
| 背景 | 星空 shader 开/关 |
| 天体 | 行星开/关、恒星开/关、两者同时开 |
| 过度绘制 | 传送门 Glow 开/关、HUD 开/关 |
| shader 质量 | `pixel_cells`、云层、噪声和 glow 参数低/中/高 |

每个组合预热至少 120 帧，采样 600 帧，丢弃前 10% 样本，报告平均值和 P95。脚本会记录 `RENDER_TOTAL_DRAW_CALLS_IN_FRAME`、`RENDER_TOTAL_OBJECTS_IN_FRAME` 和 `RENDER_TOTAL_PRIMITIVES_IN_FRAME`；GPU 实际 frame time 则使用 Godot Debugger 的 Profiler，或 macOS Instruments 的 Metal System Trace 记录。GL Compatibility 下不要把 CPU render time 当作 GPU time。

### C. 真实性与压力层

1. 用相机固定在场景中心，确保行星、恒星和空间站都在视野中；再增加“只显示单个组件”的隔离场景，避免组件被裁剪导致假低耗时。
2. 增加 1×、2×、4×、8× 天体实例数，测试 fill-rate 是否随覆盖面积增长。
3. 增加炮塔开火和爆炸压力：静止、持续开火、每秒 1/5/10 次爆炸分别测试，记录粒子数量和峰值帧时间。
4. 记录 shader 首次出现的编译尖峰，单独区分“首帧卡顿”和“稳定帧成本”；预热后的稳定样本不能掩盖首次编译问题。
5. 每次优化保存原始 CSV、运行参数、Godot 版本、机器型号、分辨率、renderer 和 git revision。

### D. 判定标准

- 稳定帧使用 P95，而不是只看平均 FPS。
- 目标帧率 60 FPS 时，单帧预算为 16.67 ms；CPU、物理、渲染不能分别都占满预算。
- 优化只有在 3 次独立运行的中位数改善至少 5%，且场景验收仍通过时才算有效。
- 首次 shader 编译峰值、持续稳定成本、战斗峰值要分别报告，不混成一个数字。

## 采样结果

| case | 平均帧时长 ms | process ms | physics ms | 活动物理对象 | 备注 |
|---|---:|---:|---:|---:|---|
| baseline | 6.906 | 2.572 | 18.427 | 38.71 | 完整场景 |
| no_background_shader | 6.915 | 3.447 | 19.139 | 38.74 | 隐藏全屏背景 |
| no_celestial_shaders | 6.903 | 2.915 | 20.040 | 39.02 | 隐藏行星/恒星 |
| no_station_turrets | 6.919 | 3.699 | 18.858 | 16.32 | 禁用空间站子树 |
| no_npc_ships | 6.894 | 2.669 | 19.399 | 28.98 | 禁用 NPC 舰处理 |
| no_hud | 6.875 | 14.328 | 18.872 | 39.12 | 隐藏 HUD |

## 三分钟真实窗口实测

运行配置：Apple M1 Pro、Godot 4.7.2、GL Compatibility（OpenGL 4.1 Metal）、1280×720；预热 10 秒，采样 170 秒，自动退出。

| case | 平均帧时长 ms | P95 帧时长 ms | process ms | P95 process ms | draw calls | P95 draw calls | rendered objects | primitives | 样本数 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| baseline | 9.862 | 17.936 | 23.723 | 35.062 | 49.08 | 74 | 55.15 | 482.72 | 17239 |

这次真实窗口测试比 headless 更有价值：draw calls 和 rendered objects 已经有有效数据。P95 帧时长略高于 16.67 ms 的 60 FPS 单帧预算，说明当前完整场景存在轻微长帧；但 `process_ms` 的监视器值明显高于总帧时长，说明 Godot 内置监视器可能跨帧更新或包含不同时间区间，后续判断应以连续采样趋势和 Profiler 火焰图为准，不能简单相加。

## 当前判断

1. 空间站炮塔是最值得优先剖析的 CPU/物理候选：关闭后活动物理对象明显减少。`StationTurret._nearest_enemy()` 每个炮塔每个物理帧都遍历 `plane` 组，12 个炮塔会放大这类查询。
2. NPC 的影响不能仅看平均 FPS。当前 NPC 已经把感知刷新降到低频，但每艘船仍有每帧 Pilot、状态机、转向和武器轮询；下一步应单独统计这些函数耗时及 NPC 数量扩展曲线。
3. headless 的 `draw_calls` 为 0，且不执行真实可见窗口的 GPU 工作，因此不能用这轮数据判断全屏背景、行星、恒星 shader 的像素成本。需要在窗口模式下固定分辨率、缩放和相机位置，使用 Godot Debugger/Rendering Profiler 复测。
4. HUD 和天体的节点数量很小，当前没有证据表明它们是 CPU 优先级热点；它们的风险更可能是 GPU 像素填充、shader 复杂度或过度绘制。
5. headless 进程退出时出现 7 个 ObjectDB 实例和 1 个资源仍在使用的警告。它不影响场景验收（`space_showcase_check: OK`），但应在正式优化前定位，避免泄漏干扰长期压测。

## 后续建议

- 为炮塔增加“每 N 帧扫描一次敌人”或共享目标缓存，并先用基准确认 12/24/48 炮塔扩展曲线。
- 为 NPC 增加 `NpcPilot.poll_command`、`NpcPerception.update`、状态机和武器策略的累计计时器。
- 在可见窗口建立背景 shader、行星 shader、恒星 shader、传送门 shader 的 A/B 场景；分别测试 720p/1080p、缩放 0.42 和 1.0。
- 记录 `render_total_draw_calls_in_frame`、`render_2d_items_in_frame`、GPU frame time；不要用 headless FPS 代替 GPU 指标。
- 每次优化后同时跑本脚本与 `space_showcase_check.gd`，保留同一硬件、分辨率、帧数和预热策略。

## 2026-09-06 跟进（共享名册 + 天体降成本）

git revision：`f56bf55` 工作区未提交改动之上。Godot 4.7.2，Apple Silicon，1280×720 窗口 case 用 `--resolution 1280x720` 与基准参数 `medium`（预热 8s / 采样 20s）。Headless 炮塔曲线用默认 `short`（2s / 8s）。

实现：

- `CombatRoster` 挂在 `Ground` 上，每 3 个物理帧扫一次 `combatant` 组；炮塔与 `NpcPerception` 读名册。无 `Ground` 的验收场景仍走原来的组遍历。
- `PerfProbe`（默认关闭）累计 `StationTurret.nearest_enemy` / `NpcPerception.rebuild` / `NpcPilot.poll_command`。
- 窗口 A/B 显示关掉 `CelestialLayer` 后 P95 从 40.4 ms 降到 28.2 ms（约 30%），超过 5% 门槛，因此只降综合场景里的行星/恒星成本：关第二层地表噪声与云影、降低 `pixel_cells` / 直径。星空与传送门开关未达门槛，未改 shader。未做爆炸对象池（`combat_idle` 的收益混有停火，无法单独归到粒子）。

### Headless 炮塔扩展（short）

| case | 平均帧 ms | P95 帧 ms | physics_ms | 活动物理对象 | nearest_enemy n / avg µs |
|---|---:|---:|---:|---:|---|
| turrets_0 | 6.900 | 8.990 | 0.645 | 23.8 | （无炮塔） |
| turrets_12 | 6.899 | 9.039 | 1.268 | 78.9 | 3496 / 5.0 |
| turrets_24 | 6.941 | 9.915 | 3.245 | 96.2 | 10195 / 4.3 |
| turrets_48 | 6.903 | 11.448 | 3.537 | 282.2 | 21135 / 2.9 |

单次 `nearest_enemy` 平均保持在约 3–5 µs，不随炮塔数变差；调用次数仍近似随炮塔线性增加（每座每物理帧仍查一次名册）。组扫描已从 O(炮塔) 降为 O(1)/3 帧。

### 窗口隔离（medium，降成本前）

| case | 平均帧 ms | P95 帧 ms | draw calls | 结论 |
|---|---:|---:|---:|---|
| baseline | 20.628 | 40.401 | 91.6 | 对照 |
| no_background_shader | 21.236 | 40.968 | 81.5 | P95 未降，不改星空 |
| no_celestial_shaders | 13.362 | 28.206 | 83.4 | P95 −30%，改行星/恒星 |
| no_portal | 22.867 | 43.227 | 89.6 | P95 未降，不改传送门 |
| combat_idle | 15.187 | 29.685 | 89.6 | 停炮有收益，但不是纯爆炸 |

### 窗口 baseline（medium，天体降成本后）

| case | 平均帧 ms | P95 帧 ms | draw calls |
|---|---:|---:|---:|
| baseline | 14.680 | 32.862 | 78.1 |

相对降成本前同一窗口协议：平均帧 −29%，P95 −19%（≥5%）。相对「完全关掉天体」仍有约 4–5 ms P95 差距，属于保留可视行星的剩余填充成本。

验收：`space_showcase_check`、`space_station_check`、`npc_escort_check`、`missile_weapon_check`、`planet_check` 均 OK。

