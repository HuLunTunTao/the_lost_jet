# `space_showcase_test.tscn` 性能基线

> **已归档（2026-09-08）**。当前协议见 [`../performance/README.md`](../performance/README.md)。下文含过时场景描述（如 6 NPC + 1 巡洋）、1280×720 与数字 case 参数。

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

## 三阵营增援场景三分钟实测

运行配置：Apple M1 Pro、Godot 4.7.2、GL Compatibility（OpenGL 4.1 Metal）、1280×720；预热 10 秒，采样 170 秒。新场景初始为 30 艘舰、6 座空间站和 72 炮塔，随后每 20 秒为三队增援。

| 全程指标 | 结果 |
|---|---:|
| 平均帧时长 | 57.149 ms |
| 有效平均 FPS（由平均帧时倒推） | 17.5 |
| P95 帧时长 | 199.220 ms |
| 平均 draw calls | 354.96 |
| P95 draw calls | 410 |
| 平均 rendered objects | 642.68 |
| 平均 primitives | 9702.18 |
| 样本数 | 2978 |

| 采样桶（秒） | 活跃舰 | 活跃炮塔 | 平均帧时 ms | P95 ms | 平均 draw calls |
|---|---:|---:|---:|---:|---:|
| 30–45 | 42 | 36 | 31.959 | 64.687 | 339.32 |
| 60–75 | 75 | 52 | 31.206 | 35.656 | 410.00 |
| 90–105 | 85 | 66 | 55.184 | 69.895 | 371.93 |
| 120–135 | 103 | 22 | 69.921 | 91.591 | 287.00 |
| 135–150 | 109 | 67 | 146.239 | 240.608 | 274.25 |
| 150–165 | 124 | 55 | 212.057 | 263.644 | 256.43 |
| 165–170 | 129 | 49 | 222.909 | 250.605 | 247.79 |

结论：当前最主要的瓶颈不是 draw calls 单独增长（后期甚至因船体/炮塔损毁而下降），而是持续增援后 CPU 侧战斗逻辑、对象数和特效/弹体生命周期叠加。舰数从约 75 增至 129 时，平均帧时由约 31 ms 恶化到约 223 ms。优先应给波次增援设活跃舰上限，并在下一轮将 `Ship._process`、武器生成/销毁、导弹和爆炸纳入 `PerfProbe`，再区分 AI、弹体和 VFX 的占比。

## 全链路探针静音三分钟实测

运行配置：Apple M1 Pro、Godot 4.7.2、GL Compatibility（OpenGL 4.1 Metal）、1280×720、`--audio-driver Dummy`；预热 10 秒，采样 170 秒。Dummy 音频驱动确保测试期间没有游戏声音。

| 全程指标 | 结果 |
|---|---:|
| 平均帧时长 | 41.508 ms |
| 有效平均 FPS | 24.09 |
| P95 帧时长 | 91.867 ms |
| 平均 / P95 physics | 10.901 / 22.613 ms |
| draw calls | 297（整个采样期稳定） |
| 最后压力桶活跃舰数 | 142 |
| 最后压力桶平均帧时 | 127.505 ms |

探针已覆盖舰船更新、NPC 指令/感知、共享战斗名册、炮塔选敌、武器槽与实际开火、普通弹体、导弹移动与爆炸、激光、近战、伤害结算、爆炸和近战 VFX。

| 探针路径 | 调用次数 | 平均 μs | P95 μs | 解释 |
|---|---:|---:|---:|---|
| `Ship.process` | 297253 | 290.5 | 713 | 包含 Pilot、开火、移动等子路径，不能与子项相加 |
| `NpcPilot.poll_command` | 297253 | 258.1 | 673 | 已是舰船循环中最重要的可分解部分 |
| `NpcPerception.rebuild` | 97504 | 211.7 | 299 | 低频感知重建仍会随舰数增加 |
| `StationTurret.nearest_enemy` | 436872 | 23.6 | 33 | 共享名册后成本较低，但调用量很高 |
| `Bullet.process` | 1430536 | 3.7 | 9 | 单发很轻，但数量达到百万级 |
| `WeaponSlot.try_fire` | 805031 | 6.3 | 4 | 包含大量冷却中失败尝试 |
| `ProjectileWeapon.spawn` | 27034 | 122.8 | 216 | 普通弹实例化的稳定成本 |
| `Weapon.fire` | 33069 | 120.8 | 235 | 包含具体武器发射路径 |
| `HomingMissile.blast` | 1218 | 114.0 | 200 | 爆炸范围遍历和伤害结算 |
| `MeleeWeapon.hit_area` | 973 | 214.1 | 261 | 圈伤扫描所有舰船 |
| `ExplosionFx.play_at` | 542 | 140.4 | 204 | 特效实例化及配置 |

本轮最明确的优化方向：

1. 先限制活跃舰数量或在超额时停止增援；从 75 艘到 142 艘，桶平均帧时由 40.746 ms 增至 127.505 ms。
2. 让 `NpcPilot.poll_command` 按距离/可见性分级降频；它是当前最大的单舰 CPU 成本。
3. 给普通弹体做对象池或上限；其单次更新轻，但三分钟内已调用 143 万次。
4. 让近战圈伤和导弹爆炸读取共享名册，并在高单位数时使用空间分区或查询半径预筛，避免完整舰队扫描。
5. 报告中的父路径与子路径是嵌套计时，禁止直接相加；后续若要绝对占比，应切换为互斥区段的 profiler。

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

## 2026-09-06 跟进（舰数上限 + NPC 降频 + 炮塔错开 + 弹体池）

git revision：`a3d77d5` 工作区未提交改动之上。Godot 4.7.2，Apple M1 Pro，GL Compatibility。

实现：

- 展示场景 `MAX_ALIVE_SHIPS = 72`：波次只填空位，超额跳过该队本波。
- `NpcPilot.poll_command` 在交战半径外按 `decision_hz` 降频；`NpcIntent` 复用；感知 cooldown 帧只更新主目标距离。
- `StationTurret` 选敌每 3 物理帧一次并按 `instance_id` 错开，缓存名册指针。
- `ProjectilePool`（上限 256）挂在 `Ground`；近战 / 导弹爆炸 / 护航威胁改读 `CombatRoster.for_each_hostile_ship`。

验收：`space_showcase_check`、`npc_pilot_check`、`space_station_check`、`melee_weapon_check`、`missile_weapon_check`、`npc_escort_check`、`projectile_pool_check` 均 OK。

### Headless medium（预热 8s / 采样 20s，`--audio-driver Dummy`）

活跃舰约 28–38。CPU 主路径对比上一轮全链路探针（约 75–142 舰、170s 窗口）：

| 指标 | 本轮 | 上一轮窗口 170s |
|---|---:|---:|
| 平均帧 ms | 11.591 | 41.508 |
| P95 帧 ms | 15.750 | 91.867 |
| 有效平均 FPS | 86.27 | 24.09 |
| `NpcPilot.poll_command` avg µs | 203.5 | 258.1 |
| `StationTurret.nearest_enemy` avg µs | 8.5 | 23.6 |
| `ProjectileWeapon.spawn` avg µs | 31.5 | 122.8 |
| `MeleeWeapon.hit_area` avg µs | 46.3 | 214.1 |
| `HomingMissile.blast` avg µs | 18.6 | 30.8 |

P95 15.75 ms 低于 16.67 ms 的 60 FPS 预算，也低于计划中的 22 ms 目标。展示混战的 `engage_radius = 2400` 覆盖整场，交战中 NPC 仍每帧 `poll_command`；主要收益来自舰数上限、感知不再每帧扫舰队、炮塔错开和弹体池。

### 窗口 long（预热 10s / 采样 170s，1280×720，Dummy 音频）

时间线里活跃舰贴着 72 不再涨到 140+。该次窗口平均帧 204.5 ms、P95 290.6 ms、仅 832 样本；与同机 headless 11.6 ms 差一个数量级，且 `TIME_PROCESS` 几乎等于帧时长。判定为后台/无焦点窗口的交换阻塞，**不能**当作 GPU 或 CPU 回归。探针仍显示调用量下降：`poll_command` 49k（原 297k）、`nearest_enemy` 163k（原 437k）、`Bullet.process` 206k（原 1430k）。

可信 CPU 数字以 headless medium 为准。窗口 GPU 应用前台可见窗口再测。
