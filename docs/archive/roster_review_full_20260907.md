# 战场寻敌审查与瓶颈归因记录（完整版）

> **已归档（2026-09-08）**。Agent 请读精简版 [`../performance/roster_review.md`](../performance/roster_review.md)。

# 战场寻敌审查与瓶颈归因记录

> **导读**：测评怎么跑见 [`README.md`](README.md)；结论摘要见 [`space_showcase_status.md`](space_showcase_status.md)。本文保留完整数据、版本对照与探针细节。

日期：2026-09-07（数据）；文档整理 2026-09-08  
场景：`res://scene/test/space_showcase_test.tscn`（初始 72 舰、6 站、72 炮塔，增援不停）  
机器：Apple M1 Pro，macOS，Godot 4.7.2-stable official  
正式窗口协议：GL Compatibility，2200×1200，CoreAudio，VSync 关，`--max-fps=0`，真实前台窗口。平均 FPS = 采样帧数 / 采样墙钟秒。  
原始 CSV/JSON：`.godot/perf_runs/roster_review/`（不要提交）。

---

## 版本对照

本文件里的数字必须和下面某一行对上，不能混用。

| 标签 | Git | 工作区 | 用于哪些结果 |
|---|---|---|---|
| **优化前** | `e76e450`（`feat: 提升综合测试场景的初始舰船数量到72`） | 干净 | 三次 30 秒窗口：`before1`–`before3` |
| **优化后（测量时）** | 父提交仍是 `e76e450`，benchmark 记为 `e76e450-working`；`source_revision=e76e450057bc36c57fde4a11363f31608ffc0c1d`；`source_diff_sha256=f1b0c976e12309c18609f77713994ec9acd1727244663c3f635ab99488e813b4` | 未提交的名册修复 + 探针分段 + 新测试 | 三次 30 秒 `after1`–`after3`；三次 180 秒 `long1`–`long3`；一次 600 秒 `endurance`；算法诊断；焦点隔离 `phase4/` |
| **名册提交** | `bdfbd66`（`feat: 增强性能探测与统计功能`，2026-09-07 12:10 +0800） | 即上面「优化后」那批改动的提交形态 | 与「优化后」代码等价 |
| **类别隔离补测** | `bdfbd66` + 未提交的 `all_no_fire` case | 另有 `space_showcase_bench_config.gd` 增加双停火档 | `bottleneck/`；**全部失焦，FPS 不作正式成绩** |
| **武器策略拆分窗口测** | HEAD `7d0262b`（已含本文档）+ 未提交的 `npc_pilot.gd` / `npc_weapon_policy.gd` / `npc_pilot_check.gd` | 选槽跟 `decision_hz`，扣扳机每帧；交战不再强制整轮感知+转向 | 三次 30 秒 `policy_split/run1`–`run3`；按游戏进程 PID 前置，不激活编辑器 |
| **动能数组弹** | HEAD `4776cd8`（策略拆分已提交）+ 未提交的 `projectile_pool` 数组动能 / `spawn_kinetic` / `for_each_near` | Ground 上 `Kind.PROJECTILE` 不再每发 `CharacterBody2D.move_and_collide`；导弹仍是节点 | 三次 30 秒 `kinetic_array/run1`–`run3`；同样只前置 benchmark 子进程 |
| **受击轮询+弹池+炮塔+buffer** | `b5cd894`（`perf: 压低受击轮询与弹池/炮塔/合批上传成本`）；测量时可能为 `eedd614` + 未提交 diff | 受击最多 10 Hz 完整决策；`collect_near`；按站共享寻敌；MultiMesh `buffer` 一次上传 | 三次 30 秒 `opt_p1p4_20260907_233055/window30`；一次 long；headless probe `probe_baseline_p2a` |
| **200 舰 60s 数组对照** | AFTER：上表动能数组工作区。BEFORE：干净 `4776cd8` 工作树（节点 `CharacterBody2D` 弹）+ 仅同步 `npcs_200` / `stress60` 配置 | 展示规则保留（6 站、72 炮塔、增援）；只把初始 NPC 提到 200 | 三次 60 秒 `npcs200_60s/after_run*` 与 `before_run*`。**压力隔离，不是 72 舰正式基线** |

`bdfbd66` 包含：

- `scripts/ground/combat_roster.gd`：提前结束与排序下界一致、换队按旧阵营清理、按「阵营+目标类型」的敌方非空桶集合失效缓存、详细统计开关
- `scripts/test/combat_roster_check.gd`、`combat_roster_lifecycle_check.gd`、`combat_roster_benchmark.gd`
- `scripts/test/space_showcase_benchmark.gd`：采样截图、焦点/零绘制计数、`git` 状态写入 env
- 探针分段：`Bullet.move_collision`、`NpcPerception.allies`、`ProjectilePool.upload`、`LaserVfxBatch.update`

种子一律 `--seed=1`。相同种子不表示相同战斗轨迹。

正式窗口跑另要求：`unfocused_frames=0`、`zero_draw_frames=0`、`window_run_valid=true`。失焦或灰窗的 FPS **作废**，脚本探针的互斥耗时仍可用来排序 CPU。

---

## 结论（先看这个）

1. **寻敌改动没有整场平均收益。** 30 秒三次中位 FPS：优化前 70.29 → 优化后 69.84，不到 5% 门槛，不能报提升。P95 从 20.46 ms 降到 18.30 ms，超过 33 ms 的帧从 17 降到 1。正确性和长帧有改善，平均帧率没有。
2. **算法层缓存网格确实快于线性**（固定输入、同查询序列）。整场 30 秒看不出来，是因为 `spatial_min_count=140` 看的是舰+站+炮塔。开场约 150，网格会开；炮塔被打掉后常退回线性。180 秒后期活舰 150+ 时网格会再打开。
3. **当前主瓶颈不是天体、星空、爆炸或 HUD。** 脚本时间大约是：NPC 每帧决策约 1/3，弹幕模拟约 1/3，寻敌索引约 1/8，激光合批/射线约 1/12。开场炮塔还在时，炮塔弹幕往往比舰炮更重；30 秒后炮塔大多消失，剩下舰 AI + 舰弹幕。
4. **武器策略拆分后，30 秒窗口中位 FPS 从 69.84 到 100.34（+43.7%），三次均 `window_run_valid=true`。** 对照的是名册修复后的 `after*`，不是 `e76e450` 优化前。收益来自交战中不再每帧满算选槽/感知/转向，开火位仍每帧更新。焦点必须是命令行拉起的游戏进程 PID，不能 `activate` 编辑器。
5. **动能数组弹在 72 舰 30 秒窗口上没有整场 ≥5% 收益。** 中位 100.30 FPS / P95 15.94 ms，对照策略拆分 100.34 / 16.27 ms。三次均 `window_run_valid=true`。不能把 72 舰 30 秒报成帧率提升；P95 略好，在跑间噪声里。这是预期：炮塔很快死光，墙钟被激光/导弹/AI 占住，`move_and_collide` 只有在活着的动能弹很多时才露头。
6. **同一套数组弹在 200 初始舰、预热 5s + 采样 60s 上过了 5% 整场门槛。** 中位 FPS 13.95 → 17.85（**+27.9%**），P95 194.36 → 101.49 ms。六次均 `window_run_valid=true`。开场活舰约 200（不是 72），峰值动能弹约 600–780。这是压力隔离，不改写第 3.1 / 3.3 / 3.4 节的 72 舰正式数字。
7. **没有优化前的 180/600 秒对照。** 长测只描述 `bdfbd66` 对应代码的绝对值。十分钟末段约 280 活舰、帧时约 190 ms。增援无上限，不能承诺固定帧率。
8. **受击轮询 + 弹池 collect_near + 炮塔共享寻敌 + MultiMesh buffer 后，72 舰 30 秒中位 118.04 FPS（+17.6% vs 策略拆分 100.34），三次 `window_run_valid=true`。** P95 13.33 ms，平均过 100、P95 未到 10 ms，部分达标。P2b 按格共享候选已撤回。long 一次 79.33 FPS / 峰值 222 舰。

---

## 1. 正确性检查

代码版本：优化后工作区（后提交为 `bdfbd66`）。Headless Godot 4.7.2。

| 检查 | 结果 |
|---|---|
| `combat_roster_check.gd` | OK（独立实体集合参照，不读被测名册） |
| `combat_roster_lifecycle_check.gd` | OK；`duplicate_notifications=0` |
| `npc_pilot_check` / `npc_escort_check` / `station_guard_restore_check` | OK |
| `space_showcase_check` / `projectile_pool_check` | OK |
| `laser_weapon_check` / `laser_vfx_orphan_check` | OK |
| `player_hud_check` / `npc_hull_cache_check` | OK |
| `npc_formation_check` | 未作为本轮回归；优化前已超时，记既有失败 |

名册行为要点：格到格距离下界才用于提前结束；点到桶距离只跳过当前桶；换队按索引旧阵营删除；同距离按注册顺序；炮塔保持严格射程。自动变换通知覆盖普通移动、传送、父节点移动；业务脚本里的显式 `mark_transform_dirty` 已去掉。

既有噪声（优化前也有，不算寻敌成本）：部分无 Ground 的检查报 `projectile_pool` meta 缺失；窗口进程退出有 CanvasItem / GLES 纹理泄漏日志。

---

## 2. 固定输入算法诊断

代码版本：优化后工作区。脚本：`scripts/test/combat_roster_benchmark.gd`。120 帧，同初态重放移动/换队/死亡/查询。下表为 `detailed=false` 的墙钟毫秒（探针关闭，避免统计本身拖慢）。

原始：`.godot/perf_runs/roster_review/algorithm_diag.jsonl`。

| 舰数 | 布局 | 线性 | 网格无缓存 | 网格+缓存 |
|---:|---|---:|---:|---:|
| 30 | 稀疏 | 163 | 531 | 133 |
| 30 | 稠密 | 164 | 175 | 108 |
| 72 | 稀疏 | 572 | 1829 | 409 |
| 72 | 稠密 | 573 | 644 | 379 |
| 150 | 稀疏 | 1898 | 5716 | 1145 |
| 150 | 稠密 | 1898 | 1756 | 1068 |

决定：保留缓存和 140 阈值。无缓存网格在稀疏布局明显慢于线性，不能当默认路径。

实战 8 秒探针（见第 4 节，该次窗口失焦）里缓存命中 6599 / 未命中 4645（约 59%）。变换通知 57966，其中重复 16899（约 29%），已在待处理字典合并，通知处理本身约 4 ms/墙钟秒。

---

## 3. 整场窗口帧时

### 3.1 预热 5s + 采样 30s，三次串行

目录：`roster_review/before*`、`after*`。全部 `window_run_valid=true`。

**优化前 `e76e450`**

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 峰值舰 |
|---|---:|---:|---:|---:|---:|---:|---:|
| before1 | 64.37 | 22.12 | 32.39 | 231.15 | 515 | 17 | 92 |
| before2 | 71.41 | 20.46 | 30.20 | 44.94 | 300 | 18 | 96 |
| before3 | 70.29 | 19.62 | 27.41 | 44.51 | 350 | 15 | 95 |
| **中位** | **70.29** | **20.46** | **30.20** |  | **350** | **17** |  |

**优化后 `e76e450-working`（= 后来的 `bdfbd66`）**

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 峰值舰 |
|---|---:|---:|---:|---:|---:|---:|---:|
| after1 | 67.83 | 18.30 | 24.42 | 33.56 | 399 | 1 | 93 |
| after2 | 69.84 | 18.89 | 24.86 | 35.09 | 373 | 1 | 97 |
| after3 | 73.22 | 18.15 | 23.31 | 33.90 | 257 | 1 | 98 |
| **中位** | **69.84** | **18.30** | **24.42** |  | **373** | **1** |  |

中位 FPS −0.6%，未过 5%。P95 −10.6%；>33 ms 帧 17→1。

采样截图（`sample_start.png` / `sample_end.png`）确认有舰、弹幕和激光。after 跑在 `probe=0` 下名册逐候选统计为 0，这是设计如此。

### 3.3 武器策略拆分后：预热 5s + 采样 30s × 3

目录：`roster_review/policy_split/run1`–`run3`。代码：`7d0262b` + 未提交选槽/扣扳机拆分。`--probe=0`。前置方式：只 `set frontmost` 命令行含 `space_showcase_benchmark.gd` 的子进程 unix id，不 `tell application "Godot"`。三次均 `unfocused_frames=0`、`window_run_valid=true`，GL Compatibility，2200×1200，CoreAudio，vsync=0。结束时炮塔多为 0、活舰约 98–101。

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 采样帧 |
|---|---:|---:|---:|---:|---:|---:|---:|
| run1 | 100.34 | 16.27 | 19.66 | 35.28 | 119 | 2 | 3011 |
| run2 | 100.92 | 15.78 | 19.60 | 35.39 | 101 | 1 | 3028 |
| run3 | 98.15 | 16.27 | 21.38 | 33.46 | 127 | 1 | 2945 |
| **中位** | **100.34** | **16.27** | **19.66** |  | **119** | **1** |  |

相对名册修复后中位 69.84 FPS / 18.30 ms P95：FPS **+43.7%**，P95 −2.03 ms。超过 5% 整场门槛。尚未与干净 `7d0262b`（无策略拆分）做三次对照；跳变应归到未提交的 pilot/policy 行为，而不是名册。未重跑 180/600 秒。

### 3.4 动能数组弹：预热 5s + 采样 30s × 3

目录：`roster_review/kinetic_array/run1`–`run3`。代码：`4776cd8` + 未提交数组动能（`source_revision=4776cd8caf46bb5b31c6f3d0d4589fded2c1864f`，`source_diff_sha256=249eda66e08ea6c8a2ebf84eb753dd15e482f08f6eb967d7e4cf88641d459efb`）。`--probe=0`，`--warmup=5 --sample=30`（与 3.1 / 3.3 对齐，不用 config 里的 `short` 2+8）。前置方式同 3.3。三次均 `unfocused_frames=0`、`zero_draw_frames=0`、`window_run_valid=true`，GL Compatibility，2200×1200，CoreAudio，vsync=0。结束时炮塔为 0、活舰约 99–101，峰值弹约 393–416（含导弹节点）。

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 采样帧 |
|---|---:|---:|---:|---:|---:|---:|---:|
| run1 | 93.45 | 16.36 | 20.39 | 39.27 | 126 | 1 | 2804 |
| run2 | 101.78 | 15.94 | 19.83 | 38.64 | 117 | 2 | 3054 |
| run3 | 100.30 | 15.86 | 19.57 | 36.74 | 116 | 1 | 3009 |
| **中位** | **100.30** | **15.94** | **19.83** |  | **117** | **1** |  |

相对策略拆分中位 100.34 FPS / 16.27 ms P95：FPS **−0.04%**，P95 −0.33 ms。未过 5% 整场门槛，**不能报提升**。相对名册修复后 69.84 / 18.30 ms 仍是策略拆分那一刀的 +43.6%，不是数组弹新贡献。run1 明显慢一截（93.45），与战斗轨迹噪声一致，中位仍落在 100 附近。未重跑 180/600 秒。

72 舰 30 秒几乎看不到数组化，是因为采样后段炮塔多为 0、峰值弹约 400（含导弹节点），墙钟仍由激光射线、导弹节点、舰 AI 和船体 `process` 主导。数组弹的代价从「每发 CharacterBody2D + `move_and_collide`」换成「池 `tick` 里的线段/名册近邻 + 障碍射线」；少几百发时，省下的物理体成本淹没在其余脚本里。正确性仍然独立成立：友军穿过去、不再卡在友军身上、Ground 统一 `tick`、无 Ground 场景仍走节点弹。

### 3.5 压力隔离：200 初始舰，预热 5s + 采样 60s（`stress60`）

目录：`roster_review/npcs200_60s/`。`--case=npcs_200 --span=stress60 --probe=0 --seed=1 --vsync=0 --max-fps=0`。展示规则保留（6 站、开场 72 炮塔、增援不停），只把 `_scale_npcs(200)` 接到已有 `npc_count` 开关。前置方式同 3.3：只 `set frontmost` 命令行含 `space_showcase_benchmark.gd` 的子进程 unix id，不 `tell application "Godot"`。六次均 `unfocused_frames=0`、`zero_draw_frames=0`、`window_run_valid=true`，GL Compatibility，窗口 / content scale / render target 2200×1200，CoreAudio，vsync=0。

**AFTER**（当前工作区数组动能，`source_revision=4776cd8…`，`source_diff_sha256=32c64dbd…`）

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 开场舰 / 弹 | 峰值舰 / 动能弹 / 导弹 |
|---|---:|---:|---:|---:|---:|---:|---|---|
| after1 | 17.85 | 101.49 | 112.19 | 130.56 | 1072 | 1017 | 200 / 330 | 252 / 689 / 25 |
| after2 | 17.37 | 102.03 | 111.13 | 130.05 | 1043 | 1006 | 199 / 318 | 255 / 674 / 34 |
| after3 | 17.91 | 97.13 | 107.68 | 128.34 | 1075 | 1012 | 200 / 298 | 249 / 639 / 26 |
| **中位** | **17.85** | **101.49** | **111.13** |  | **1072** | **1012** |  |  |

**BEFORE**（detach 工作树干净 `4776cd8`，节点弹；只多了 case/span 名，无 `spawn_kinetic`）

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 | 开场舰 / 弹 | 峰值舰 / 池弹 / 导弹 |
|---|---:|---:|---:|---:|---:|---:|---|---|
| before1 | 13.98 | 194.36 | 203.72 | 218.12 | 839 | 836 | 200 / 469 | 252 / 676 / 30 |
| before2 | 13.79 | 184.39 | 196.93 | 212.86 | 828 | 818 | 200 / 479 | 252 / 600 / 25 |
| before3 | 13.95 | 196.46 | 207.18 | 222.01 | 838 | 822 | 200 / 473 | 251 / 781 / 26 |
| **中位** | **13.95** | **194.36** | **203.72** |  | **838** | **822** |  |  |

中位 FPS **+27.9%**，P95 **−47.8%**（−92.9 ms）。过 5% 整场门槛。`>16.67` / `>33.33` 的绝对帧数 AFTER 更大，是因为同样 60s 墙钟里帧更多（约 1070 vs 830）；几乎所有帧仍 >33 ms，数组化把长帧从 ~190 ms 压到 ~100 ms，没有把 200 舰打回 16 ms。峰值导弹仍约 25–34，激光未改。

未再加 250 / 300：200 已经给出有效中位差。`npcs_250` / `npcs_300` 已登记在 `space_showcase_bench_config.gd`，未知名仍退出码 2。

### 3.2 优化后 180s × 3 与 600s × 1

无优化前对照。预热 10s + 采样 170s / 590s。全部 `window_run_valid=true`。代码：`e76e450-working` = `bdfbd66`。

| 跑 | FPS | P95 ms | P99 ms | max ms | 峰值舰 | 峰值弹 | 后期 15s 均帧 | 后期舰 / 弹 |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| long1 | 39.29 | 48.81 | 58.20 | 153.9 | 154 | 672 | 42.4 | 145 / 429 |
| long2 | 42.17 | 45.69 | 61.86 | 74.5 | 171 | 691 | 42.1 | 162 / 319 |
| long3 | 40.62 | 48.17 | 60.16 | 89.5 | 170 | 788 | 43.7 | 164 / 333 |
| **中位** | **40.62** | **48.17** | **60.16** |  |  |  |  |  |
| endurance | 19.35 | 197.18 | 215.28 | 271.8 | 292 | 762 | 187.5 | 280 / 607 |

180 秒结束约生成 291 舰；600 秒结束生成 703、死亡 417、活舰约 286。

---

## 4. CPU 探针（脚本互斥耗时）

探针本身有成本。`--probe=1` 的 FPS **不是**正式成绩。父子探针不相加。

### 4.1 预热 2s + 采样 8s（`phase4/probe_baseline`）

代码：优化后工作区。`unfocused_frames=414`，窗口成绩作废。只用 `sum_us`。

叶子 / 父减子后，单位 ms/墙钟秒：

| 名次 | 对象 | ms/s | 次数 | 备注 |
|---:|---|---:|---:|---|
| 1 | `Bullet.move_collision` | 96 | 197169 | `Bullet.process` 其余约 32 |
| 2 | `NpcWeaponPolicy.evaluate`（不含友军射线） | 71 | 28164 | `decision_hz=6`，交战中几乎每帧满算 |
| 3 | `NpcPilot.poll_command` 其余 | 61 | 28983 | 含 fill_intent |
| 4 | `NpcPilot.steering` | 42 | 28164 | 与策略同频 |
| 5 | `Ship.process` 其余 | 42 | 28983 | 瞄准、开火、阻尼 |
| 6 | `CombatRoster.nearest_hostile_ship` | 41 | 10748 | 套在炮塔寻敌 |
| 7 | `CombatRoster.nearest_hostile_combatant` | 37 | 4440 | 套在感知 rebuild |
| 8 | `Ship.move_collision` | 36 | 28983 | |
| 9 | `LaserVfxBatch.update` | 26 | 414 | |
| 10 | `Weapon.fire` / 生成 | 24 | 2393 | |
| 11 | `LaserBeam.raycast` | 19 | 25223 | 多半套在 `LaserWeapon.physics` |
| 12 | `ProjectilePool.upload` | 16 | 414 | |
| 13 | `NpcPerception.allies` | 7 | 3943 | |

### 4.2 预热 5s + 采样 8s（`bottleneck/probe_baseline`）

代码：`bdfbd66`。同样全部失焦。归并后的类别（已扣父子）：

| 类别 | ms/墙钟秒 | 占已探测脚本 |
|---|---:|---:|
| NPC AI（策略/转向/感知/fill_intent） | 240 | 34% |
| 弹幕模拟（弹体碰撞+池上传+导弹+伤害） | 227 | 32% |
| 寻敌索引（名册+炮塔 nearest） | 82 | 12% |
| 特效（激光合批/射线/近战/爆炸） | 54 | 8% |
| 船体移动 | 48 | 7% |
| 舰上其余（瞄准/try_fire/阻尼） | 49 | 7% |

此档 AI 最大叶子：武器策略约 84 ms/s。弹幕最大叶子：`Bullet.move_collision` 约 148 ms/s。爆炸播放可忽略。

两次探针的绝对 ms/s 因预热、炮塔存活数、失焦而不同，**排序一致**：弹体碰撞与武器策略是前两名。

---

## 5. 隔离开关（整帧墙钟，含 GPU）

隔离语义：`hide` 只隐藏；`stop_script` 停处理并隐藏；`stop_fire` 仍思考、仍移动，只禁止开火。隐藏不等于停火。

### 5.1 有焦点（可引用）

代码：优化后工作区。`--probe=0`，预热 2s + 采样 8s。目录：`phase4/iso_*`。全部 `window_run_valid=true`。

| case | FPS | 均帧 ms | 相对 baseline |
|---|---:|---:|---|
| baseline | 59.97 | 16.67 | — |
| npc_no_fire | 73.34 | 13.64 | 省 3.03 ms；炮塔仍开火 |
| hide_background | 62.99 | 15.87 | 约 0.80 ms |
| hide_celestial | 59.37 | 16.84 | 无收益 |

短测比 30 秒正式档更「炮塔密集」（预热更短），所以绝对 FPS 低于 30 秒中位 70，只能看差值。

### 5.2 无焦点（只看方向，FPS 作废）

代码：`bdfbd66` + 未提交 `all_no_fire`。预热 5s + 采样 8s。目录：`bottleneck/`。`unfocused_frames` 等于全部采样帧。

方向：停炮塔开火 ≥ 停舰开火；舰+炮塔都停火 ≈ 停掉全部 NPC 脚本；隐藏舰精灵 / 天体 / 星空 / 关掉舰碰撞都接近零。与第 5.1 节和第 4 节一致：贵的是还在算、还在打、还在撞，不是那几张背景图。

---

## 6. 建议的下一轮

不自动实施。保持 72 初始舰、增援、AI 频率、射速和画面。

1. 72 舰 30 秒中位已到 118 FPS；P95 仍约 13 ms。下一刀更可能是激光射线、导弹节点、或 `Ship.process` 里非 AI 部分。不要再靠减单位或停火刷分。
2. 名册网格：只在 180 秒、combatants≥140 时值得再比。long 后期 210+ 活舰时均帧约 22 ms。
3. 弹池按格共享候选已试过，候选集膨胀得不偿失；不要无测量再扩大广相半径。
4. 天体 shader：短窗口无收益。

选槽/扣扳机拆分已在 72 舰 30 秒窗口过 5% 门槛（中位约 100 FPS）。数组动能弹在该协议上仍约 100 FPS；200 初始舰 / 60 秒才量出相对节点弹的 +27.9%。180 秒增援后的绝对值未按数组弹重测。窗口测必须前置游戏 PID，不能激活编辑器。

---

## 7. 2026-09-07 晚：受击轮询 / 弹池广相 / 炮塔共享寻敌 / MultiMesh buffer

代码：已合入 `b5cd894`（测量目录 `opt_p1p4_20260907_233055/`）。原始：`source_revision=eedd614…`。

行为变化（P1，已确认接受）：受击后由「0.3 s 内每帧完整决策」改为「受击瞬间算一次，之后按 `decision_hz`；连续受击最多 10 Hz」。开火位仍每帧 `evaluate_fire`。

P2b（弹体按格共享候选）在 headless 探针里把 `ProjectilePool.collide` 从 13.9 μs 抬到 19.4 μs（格半径过大、候选集膨胀），已撤回。保留 P2a：`collect_near` 无 Callable、`NpcHull.shape_list` 缓存、静态目标按 `index_version` 重建。

### 7.1 Headless 探针 2s+8s（`--probe=1`，非正式 FPS）

对照同日 A/B `ab_ai_20260907_225647/probe_baseline`。

| 叶子 | 优化前 n / avg_us | 优化后 n / avg_us | 备注 |
|---|---|---|---|
| `NpcPilot.steering` | 22530 / 12.2 | 4519 / 14.2 | 完整轮询约 1/5 |
| `NpcPilot.poll_command` | 44712 / 42.8 | 67806 / 18.0 | 热路径变短；帧更多所以 n 更大 |
| `StationTurret.nearest_enemy` | 10508 / 34.3 | 11439 / 9.7 | 按站共享候选 |
| `ProjectilePool.collide` | 219808 / 13.9 | 279668 / 13.2 | Callable 去掉；shape_list 命中 9491/9497 |
| `ProjectilePool.sim`（每帧） | 637 / 5178 | 963 / 4135 | |
| `LaserVfxBatch.update` | 637 / 515 | 963 / 317 | buffer 上传 |
| headless mean FPS | 79.6 | 120.3 | 探针开着，只看方向 |

### 7.2 窗口 5s+30s × 3（正式，`probe=0`）

对照第 3.3 节策略拆分中位 100.34 FPS / 16.27 ms P95，以及第 3.4 节动能数组 100.30 / 15.94。三次均 `window_run_valid=true`。结束时活舰约 95–97、炮塔 0–6。

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 |
|---|---:|---:|---:|---:|---:|---:|
| run1 | 118.04 | 13.38 | 15.79 | 49.96 | 28 | 1 |
| run2 | 114.70 | 12.85 | 15.02 | 54.39 | 15 | 3 |
| run3 | 119.09 | 13.33 | 15.79 | 77.36 | 24 | 3 |
| **中位** | **118.04** | **13.33** | **15.79** |  | **24** | **3** |

相对策略拆分：FPS **+17.6%**（过 5% 整场门槛），P95 −2.94 ms。平均已过 100；P95 仍高于 10 ms，标为部分达标。`sample_start.png` 确认动能弹 MultiMesh、激光线仍在画。

### 7.3 窗口 long（10s+170s × 1）

`window_run_valid=true`，`unfocused_frames=0`。峰值活舰 222、动能弹 370、导弹 30。结束 spawned=291 dead=71 ships=220。后期 15s 桶：t=150 均帧 23.1 ms / 212 舰；t=165 均帧 21.9 ms / 213 舰。

| 跑 | FPS | P95 ms | P99 ms | max ms | >16.67 | >33.33 |
|---|---:|---:|---:|---:|---:|---:|
| long1 | 79.33 | 21.62 | 27.70 | 64.51 | 2533 | 20 |

对照第 3.2 节名册修复后 long 中位 40.62 FPS（当时还没有策略拆分/数组弹）。本 long 没有「仅策略拆分」对照，不能把 40→79 全归到本轮四刀。增援仍无上限，不能承诺固定帧率。

### 7.4 正确性

`npc_pilot_check`（含连续受击 0.3s 内触发 ≤4）、`npc_hull_cache_check`、`combat_roster_check`（`collect_near` 与 `for_each_near` 同序）、`projectile_pool_check`、`kinetic_projectile_check`、`kinetic_casualty_check`、`space_station_check`（共享候选与名册同目标）、`station_guard_restore_check`：OK。Headless Dummy 上 `MultiMesh.buffer` 读回为空，布局以窗口截图为准。
