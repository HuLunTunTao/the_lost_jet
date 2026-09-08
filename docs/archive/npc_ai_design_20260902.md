# NPC 飞船 AI 设计

> **已归档（2026-09-08）**。核心 AI（`NpcPilot`、状态机、编队/护航）已实现；文首「静止桩 / 待实施」已过时。实现参考 `scripts/entity/ship/npc/`。

日期：2026-09-02
状态：~~设计稿，待确认后实施~~ **已实现（本文作历史设计记录）**
范围：`Ship` 的程序化 NPC 驾驶员（状态机 + 偏好数据 + 武器距离策略）。不含任务系统、太空港、编队协调。

## 1. 现状与约束

### 1.1 现状

- `Pilot → ShipCommand → Ship → WeaponSlot → Weapon` 分层已就位；AI 只需实现新的 `Pilot`，不改 `Ship` 物理与武器核心。
- 现有 `NpcPilot`（`scripts/entity/ship/npc_pilot.gd`）是静止桩：不推进、不开火、不转向。
- `scene/test/ship_loadout_test.tscn` 有 6 艘 `team_id = 1` 的 `NpcShip` 作为靶子。
- 联机远程玩家使用空 `Pilot`，说明输入与物理已分离；NPC 只需在服务器端本地 `poll_command`。

### 1.2 决定设计的两个约束

**推进方向 = 瞄准方向。** `Ship._process` 里 `toward_direction = cmd.aim_direction`，推力沿该方向；船不能横移。AI 每帧必须在「朝目标瞄准开火」与「朝运动方向推进」之间取舍。Steering 层专门解决这个冲突。

**资源有限。** 燃料 100、消耗 2/s，约 50 秒推进；四槽弹药约 98 发投射 + 10 发激光。阻尼 `zeta` 是常数减速，不是速度比例，持续推进速度会无限上涨。AI 必须会松油门滑行，并限制目标速度。

## 2. 总体架构

```
NpcPilot (extends Pilot)                     scripts/entity/ship/npc/npc_pilot.gd
 ├─ profile: NpcProfile (Resource)           行为偏好数据，.tres 预设
 ├─ _perception: NpcPerception (RefCounted)  找敌人 / 友军 / 威胁，低频刷新
 ├─ _brain: 状态机（enum + match）            决定当前状态、目标船、目标点
 ├─ _weapon_policy: NpcWeaponPolicy          选槽位、给出理想交战距离、判断能否开火
 └─ _steering: NpcSteering                   把「想去哪 / 想打谁」翻译成 aim + thrusting
```

每帧数据流：

```
perception(低频) → brain 选 state 与 target → weapon_policy 给 desired_range 与可开火槽
→ steering 解决 aim/thrust 冲突 → 写 ShipCommand
```

Perception / WeaponPolicy / Steering 都是「输入 ship + 感知快照，输出结构体」的纯函数风格，可在 `scripts/test/` 里 headless 单测。

## 3. 数据层

### 3.1 `NpcProfile`（新 Resource）

路径：`scripts/entity/ship/npc/npc_profile.gd`，预设放 `resource/ship/npc/`。

```gdscript
class_name NpcProfile
extends Resource

enum Personality { NORMAL, AGGRESSIVE, DEFENSIVE, COWARD }
enum AttackStyle { NORMAL, BOLD }
enum Duty { FREE, GUARD }

@export var personality: Personality = Personality.NORMAL
## 普通进攻重视武器理想距离；大胆进攻会压近并提高持续施压意愿
@export var attack_style: AttackStyle = AttackStyle.NORMAL
## GUARD 是职责，不是性格；任何性格都可承担保护任务
@export var duty: Duty = Duty.FREE
## 主动追击半径；DEFENSIVE 只在此半径内应战
@export var engage_radius: float = 900.0
## 离「家」/保护对象超过此距离就回头（DEFENSIVE / GUARD 用）
@export var leash_radius: float = 400.0
## HP 低于此比例进入 FLEE（NORMAL=0.15，COWARD=0.7）
@export var flee_hp_ratio: float = 0.15
## FLEE 后 HP 回到此比例以上，或脱离威胁 N 秒才回战，避免阈值边缘抖动
@export var flee_exit_hp_ratio: float = 0.5
@export var flee_safe_seconds: float = 4.0
## 燃料低于此比例不再主动追击，只滑行 / 转向开火
@export var low_fuel_ratio: float = 0.2
## 目标速度上限，避免常数阻尼下无限加速
@export var max_speed: float = 350.0
## 大胆进攻的压近比例与防撞下限
@export var bold_range_multiplier: float = 0.65
@export var minimum_safe_range: float = 80.0
## 手感参数：瞄准抖动（度）、决策频率（Hz）
@export var aim_noise_deg: float = 3.0
@export var decision_hz: float = 6.0
## 保护行为：在保护对象与威胁连线上、距保护对象多远站位
@export var guard_offset: float = 90.0
```

预设五份：

| 文件 | personality | attack_style | flee_hp_ratio | 其他 |
|---|---|---|---|---|
| `normal.tres` | NORMAL | NORMAL | 0.15 | 标准索敌与交战距离 |
| `aggressive.tres` | AGGRESSIVE | BOLD | 0.05 | 主动追击，默认采用大胆进攻 |
| `defensive.tres` | DEFENSIVE | NORMAL | 0.25 | leash_radius 400 |
| `coward.tres` | COWARD | NORMAL | 0.7 | flee_exit 0.85 |
| `guard.tres` | NORMAL | NORMAL | 0.15 | duty=GUARD，guard_offset 90 |

三个概念保持正交：

- **性格偏好（Personality）**：决定何时主动接战、何时逃跑、追击多远。
- **进攻方式（AttackStyle）**：决定进入 ATTACK 后采用普通进攻还是大胆进攻。进攻型 NPC 默认使用 BOLD；其他类型默认 NORMAL，但数据上允许自由组合。
- **当前状态（State）**：运行时的 IDLE / ATTACK / FLEE / GUARD / RETURN。

`GUARD` 是任务职责与运行时状态，不属于性格。这样可以存在「进攻型护卫」或「怯战型护卫」，保护对象消失后仍按其自身性格行动。

### 3.2 `WeaponLoadout` 新增射程字段

按 AGENTS.md「属性来源是 Loadout」，武器的交战距离写在数据上：

```gdscript
## AI 用：理想交战距离与最大有效距离
@export var preferred_range: float = 450.0
@export var max_range: float = 900.0
```

默认配装（`resource/ship/default_ship_loadout.tres` 与 `ShipLoadout.make_default()` 同步）：

| 槽 | 武器 | preferred | max | 理由 |
|---|---|---|---|---|
| Q | 投射 40 发 | 450 | 900 | 通用中距 |
| W | 激光 | 250 | 600 | 即时命中、1 秒持续、一发 10% 弹药，近距离才划算 |
| E | 投射 28 发 | 450 | 900 | 同 Q |
| R | 投射 20 发 | 650 | 1100 | 定位为远程，可拉高 `bullet_speed` |

「某些武器偏近、某些偏远」通过改 .tres 实现，不碰 AI 代码。

## 4. 状态机（Brain）

```
IDLE ──发现敌人(在 engage_radius 内；AGGRESSIVE 主动扩大搜索范围)──▶ ATTACK
ATTACK ──hp < flee_hp_ratio──▶ FLEE
ATTACK ──DEFENSIVE 且离 home > leash_radius──▶ RETURN ──到 home──▶ IDLE
FLEE ──hp ≥ flee_exit_hp_ratio 或 安全 flee_safe_seconds──▶ 进入 FLEE 前的状态
GUARD ──有威胁靠近保护对象──▶ GUARD 内部：拦截站位 + 顺带开火
GUARD ──保护对象死亡──▶ 按 personality 退化为 ATTACK / IDLE
任意 ──燃料 < low_fuel_ratio──▶ 标记贫油：不再推进追击，只允许转向开火
```

每个状态输出统一的 `NpcIntent`：

```gdscript
class_name NpcIntent
extends RefCounted

var target_ship: Ship        # 想打谁，可空
var move_goal: Vector2       # 想去哪，世界坐标
var desired_range: float     # 与 target 的理想距离，来自 weapon_policy
var allow_fire: bool
var allow_thrust: bool
```

状态细节：

- **ATTACK / NORMAL**：`move_goal` 为与目标保持武器 `preferred_range` 的接近 / 环绕点。优先稳定命中和节约燃料，进入射程后减少推进，避免无意义贴脸。
- **ATTACK / BOLD**：主动压迫目标，将实际期望距离缩短为 `preferred_range * bold_range_multiplier`（默认 0.65）；即使已有远程武器可射，也会优先靠近到高命中率区域。它缩短射击窗口之间的机动间隔，允许连续追击，并在武器选择时偏向近距、高伤害武器。BOLD 仍遵守最低安全距离，避免与目标直接碰撞。
- **FLEE**：去向是远离所有威胁的合力方向，并偏向 home / 友军；`allow_fire = true`，若敌人绕到正前方仍开火。
- **GUARD**：`move_goal = protectee.pos + (threat.pos - protectee.pos).normalized() * guard_offset`。船体在 layer 2，`bullet.gd` 撞到 `CharacterBody2D` 即结算，物理上能挡子弹；同队子弹被 `team_id` 过滤，不误伤。
- **RETURN**：arrive(home)。home 为出生位置，可运行时改。

## 5. 武器策略（WeaponPolicy）

输入：`ship.weapon_slots`、到目标距离、目标视线。输出：`desired_range` 与本帧 `fire_slots`。

1. 过滤可用槽：`weapon.can_fire and weapon.ammo >= ammo_cost`。
2. 选主武器：距离已在 `[0, max_range]` 内的优先；多个则取 `preferred_range` 与当前距离最接近者。都不在范围内则取 `preferred_range` 最接近当前距离者，作为「要追到的距离」。
3. `desired_range = 主武器.preferred_range`。
4. 开火判定：目标在 `max_range` 内，且预判方向与 `facing_direction()` 夹角小于阈值（投射 6°，激光 3°）。激光额外要求前方射线无友军。
5. 弹药节约：投射武器命中角度阈值随距离收紧；激光只在距离 < preferred 且 HP 压力不大时使用。

进攻方式对 WeaponPolicy 的修正：

- **NORMAL**：保持武器原始 `preferred_range`；同等条件优先弹药充足、命中率高的武器，不为近距武器主动冒险贴近。
- **BOLD**：交战距离乘 `bold_range_multiplier`；同等条件优先近距、高 DPS 武器，W 激光的使用权重提高。若近距武器无弹药，则退回普通选槽逻辑。
- 两种方式都不得绕过 `can_fire`、弹药、最大射程、友军射线和最低安全距离检查。

**投射预判。** `bullet.gd` 不继承母船速度（`velocity += dir * speed`），解标准拦截方程：求 t 使
`|target_pos + target_vel * t - muzzle| = bullet_speed * t`，取最小正根；无解则瞄准当前位置。此函数独立、可单测。

## 6. Steering：解决「瞄准 vs 推进」冲突

先算理想速度 `v_des`（长度限制在 `max_speed`），再算需要的推力方向 `thrust_dir = (v_des - velocity).normalized()`。

`v_des` 来源：

| 状态 | v_des |
|---|---|
| ATTACK | arrive + orbit 混合，保持 `desired_range` |
| FLEE | 远离威胁合力方向 × 逃跑速度 |
| GUARD | arrive(站位点) |
| RETURN | arrive(home) |

每帧决策：

| 条件 | aim_direction | thrusting |
|---|---|---|
| `\|v_des - velocity\|` 小于容差（已在合适轨道） | 预判射击方向 | false，滑行省油 |
| 速度误差大，且 `thrust_dir` 与射击方向夹角 < 25° | 射击方向 | true，顺带修正 |
| 速度误差大，方向差异大 | `thrust_dir` | true |
| 目标在 `max_range` 内且主武器 `can_fire`，误差不过分 | 射击方向，进入 ≤ 0.4 s 射击窗口 | false |

最后一行是「射击窗口」计时器：武器就绪时给一小段时间对准开火，再回到机动。表现为「飞—停—转身打一枪—再飞」，与人类开这艘船的手感一致。

`aim_noise_deg` 在此叠加高斯抖动，作为难度旋钮。

## 7. Perception

- 每 `1 / decision_hz` 秒刷新一次，各 NPC 随机相位错开，避免同帧尖峰。
- 从 `get_tree().get_nodes_in_group("plane")` 过滤 `is Ship and not is_dead and team_id != mine`。
- 目标选择：AGGRESSIVE / DEFENSIVE 追最近；GUARD 追离保护对象最近；COWARD 同 DEFENSIVE。
- 威胁列表：所有敌船。躲子弹（子弹入 `"bullet"` 组）留给后续阶段。
- 记录 `last_seen_pos`，目标离开范围先去最后位置再放弃。

## 8. 接线

`Ship` 增加导出项：

```gdscript
@export var use_player_pilot: bool = false
@export var npc_profile: NpcProfile       # 空则沿用静止桩
@export var guard_target_path: NodePath   # GUARD 用
```

`_setup_pilot()` 分支：

- `use_player_pilot` → `PlayerMousePilot`
- `npc_profile != null` → 新 `NpcPilot`
- 否则 → `IdlePilot`（现有静止 `NpcPilot` 改名，连 `.uid` 一起移动）

保护对象也支持运行时指定：`npc_pilot.set_guard_target(node)`，方便以后任务系统分配。

## 9. 联机（第二阶段）

服务器权威下 NPC 只在服务器跑 `NpcPilot`，客户端只收同步。需要 `scene/entity/ship/npc_ship.tscn`：继承 `ship.tscn`，加 `MultiplayerSynchronizer`（复制 position / RotationNode.rotation / hp / 四槽 ammo / is_dead，同 `multiplayer_ship.tscn` 配置），不加 `PlayerInputMultiplayerSynchronizer`。`multiplayer_ground.gd` 服务端 spawn 时使用。首版不做。

## 10. Brain 实现方式对比

| 方案 | 说明 | 优点 | 缺点 |
|---|---|---|---|
| A. enum 状态机 + match（首版采用） | `NpcPilot` 内 `enum State`，`match` 分发到 `_tick_attack()` 等 | 文件少、可读；调试打印 state 即可 | 状态多了函数膨胀 |
| B. 状态节点树 | `StateMachine` + `State` 子节点脚本 | 编辑器可见、可热插拔 | 对 4–5 个状态过重 |
| C. 效用 AI | 每个行为打分取最高 | 偏好表达力强、过渡平滑 | 难预测、难调、不好写验收 |

采用方案B

## 11. 文件清单

```
scripts/entity/ship/npc/
  npc_profile.gd          NpcProfile Resource
  npc_pilot.gd            状态机 + 组装
  npc_intent.gd
  npc_perception.gd
  npc_weapon_policy.gd
  npc_steering.gd         动力学转向与侧滑补偿
  npc_nav_grid.gd         AStarGrid2D 运行时障碍扫描与视线平滑
  npc_formation.gd        虚拟锚点编队控制器（WEDGE/LINE/COLUMN）
  npc_escort.gd           多船护航环绕 / 威胁弧收拢
  npc_hull.gd             碰撞形外扩 SDF（圆/矩形/胶囊）
  npc_travel_state.gd     NpcTravelState 巡航与局部绕障
scripts/entity/ship/
  idle_pilot.gd           现 npc_pilot.gd 改名（连 .uid）
  weapon_loadout.gd       + preferred_range / max_range
  ship_loadout.gd         make_default() 补射程
  ship.gd                 _setup_pilot 分支、两个 export、speed()
scripts/entity/obstacle/
  building.gd             Building 静态建筑（受击/闪白/摧毁重构网格）
scene/entity/obstacle/
  building.tscn           静态不规则重叠矩形建筑
resource/ship/npc/
  normal.tres  aggressive.tres  defensive.tres  coward.tres  guard.tres
resource/ship/default_ship_loadout.tres   补射程与 fuel_amount_max
scene/test/
  ship_loadout_test.tscn  6 艘 NPC 分挂不同 profile；1 艘 GUARD 保护另 1 艘
  npc_formation_nav.tscn  障碍场三船编队寻路场景
  npc_escort_test.tscn    橙船玩家 + 五艘蓝护卫环绕挡弹
scripts/test/
  npc_pilot_check.gd      headless：拦截解、状态迁移阈值、武器选择
  npc_formation_check.gd  headless：槽位几何、建筑受击、90s编队绕障抵达
  npc_escort_check.gd     headless：护航槽位几何、20s 跟随、挡弹统计
```

## 12. 验收标准

- F6 `scene/test/ship_loadout_test.tscn`：
  - 普通型 NPC 使用普通进攻，保持当前武器的理想距离；HP 低于 15% 时进入 FLEE。
  - 进攻型 NPC 主动扩大索敌和追击范围，并默认使用大胆进攻：压近到约 `preferred_range × 0.65`，更偏好近距高伤武器。
  - 怯战型 HP 到 70% 掉头逃跑，拉开距离后回来。
  - 守卫型始终插在玩家与被保护船之间；玩家子弹先打到守卫。
- 单 NPC 60 秒内燃料不归零（会滑行）。
- 一场战斗结束时 NPC 剩余弹药 > 0 且非满（会打也不乱打）。
- `npc_pilot_check.gd`：拦截解对静止 / 匀速目标误差 < 1 px；`flee_hp_ratio` / `flee_exit_hp_ratio` 迁移无抖动。

## 13. 已做假设

1. 允许在 `WeaponLoadout` 上加 `preferred_range` / `max_range`，而不是按 `Kind` 硬编码距离。
2. 现有静止 `NpcPilot` 改名为 `IdlePilot`；新 `NpcPilot` 承担战斗 AI。
3. 首版只做单机测试场景；联机 `npc_ship.tscn` 放第二阶段。
4. 首版不做躲子弹与捡燃料，只做贫油时停止追击。
5. R 槽在数据上定位为远程武器，用来体现「不同武器不同距离」。
6. 普通型的逃跑阈值为 15%；进攻型默认逃跑阈值为 5%，该值仍可在 profile 中调整。
7. 大胆进攻不是独立状态，而是 ATTACK 状态内的策略；进攻型 NPC 默认绑定该策略。

## 14. 后续阶段

- 躲子弹：子弹入组，Perception 输出来袭子弹，Steering 加侧向规避项。
- 捡燃料：贫油时把 `fuel` 组道具当 move_goal。
- 联机 PvE：第 9 节。
- 战斗中编队机动与动态呼叫支援：基于第 15 节编队基础，进一步拓展遇敌后保持阵型的战术移动。
- Travel 途中遇敌接战、主动摧毁建筑开路。
- 岩石被撞开后的动态 `rebuild()`（目前主要监听建筑 `destroyed`）。

## 15. 寻路、障碍与编队系统 (Pathfinding, Obstacles & Formations)

### 15.1 静态建筑障碍（Building）

- **外形与物理结构**：`scene/entity/building/building.tscn` + `building_block.tscn`。关卡里直接拖建筑根节点，复制/移动/改 `BuildingBlock.size` 用重叠白色矩形拼外形；岩石拖 `rock.tscn`（`anchored` 默认冻住）。`blocks: Array[Rect2]` 仅给测试脚本重建用，手摆时留空。
- **生命周期与受击反馈**：整座建筑共享一个 HP 池（默认 400）。对外暴露 `func hit(value: int)`，受击时触发平滑闪白补间，HP 归零后转入废墟模式（所有碰撞形状禁用、调制色彩变暗、移出 `obstacle` 组并发出 `destroyed` 信号）。
- **伤害链路兼容**：建筑是冻住的 `Combatant`（`CharacterBody2D`）。`bullet.gd` 命中 `CharacterBody2D` 时按 `team_id` 判断友军；岩石等遗产 `StaticBody2D` 仍走 `hit`。

### 15.2 A* 栅格寻路器（NpcNavGrid）

- **运行时动态扫描**：脚本 `scripts/entity/ship/npc/npc_nav_grid.gd`，基于 `AStarGrid2D` 与 `PhysicsDirectSpaceState2D.intersect_shape` 探测物理层 3（障碍层，涵盖岩石与建筑）。在扫描中以 `clearance`（安全外扩间隙，默认 36–40px）进行膨胀标记，保证规划路径远离障碍物边缘。
- **视线平滑与拉直（Smoothing）**：通过无射线开销的步长栅格采样探测 `has_line_of_sight(from, to)`。`find_path` 获取格子路径后进行贪心向后视线跳点，去除拐弯折线，生成平滑直达路标点。
- **动态重构（Rebuild）**：自动连接场景中所有建筑的 `destroyed` 信号，在建筑崩塌后延迟触发 `rebuild()`，即时打通被碎屑阻隔的航道。

### 15.3 虚拟锚点编队控制器（NpcFormation）

- **虚拟锚点机制**：以所属编队各舰艇初始质心生成虚拟领航点（Anchor），锚点利用 `NpcNavGrid.find_path` 获取全局航线并以 `cruise_speed`（巡航速度）推进。
- **槽位阵型几何**：支持 `WEDGE` / `LINE` / `COLUMN`。默认间距按成员碰撞包围圆（圆/矩形/胶囊/凸多边形）自动计算：直径 × `hull_packing`。
- **通道收拢**：沿航向前探左右净空，把横向槽位缩放到通道半宽减去船体半径；过窄时收成纵队，避免侧翼撞墙。
- **掉队协同与速度缩放**：每帧计算编队成员最大掉队距离 `max_lag`，只统计「落后 / 偏侧」分量；冲到槽位前方的船自己滑行等锚点，不会让锚点停下。`max_lag > catch_up_distance` 时锚点停下等归队，接近阈值时先减速。
- **锚点动力学与船体匹配（防往返摇摆）**：成员无法倒车，只能靠 `zeta`（约 25 px/s²）滑行减速。因此锚点加减速被限制在 `ANCHOR_ACCEL = 90` / `ANCHOR_DECEL = 38`，急弯前按弯角提前收油（`_corner_speed_limit`），终点前按 `sqrt(2·decel·remain)` 提前减速。锚点若减速快于成员，成员必然冲过槽位再掉头，这就是之前的「摇摆往返」。
- **通道收拢速率限制**：`_lateral_scale` 以每秒 1.2（收拢 ×1.6）的速率过渡，槽位不再随探测结果逐帧跳变。
- **起步槽位按距离贪心分配**：避免成员交叉穿越、逆着航向去占位。
- **抵达判定**：锚点抵达且所有舰艇进入槽位 `arrive_radius` 后发出 `arrived` 信号并注销巡航状态。

### 15.4 巡航状态与动力学飞控（NpcTravelState & NpcSteering）

- **NpcTravelState（巡航状态）**：作为 `NpcState` 状态机节点，与编队控制器绑定。视线通畅时将槽位作为 `move_goal` 并把锚点速度作为 `feedforward_velocity`；若视线被障碍遮挡，自动调用局部 `nav_grid.find_path` 获取安全拐点绕障脱困。
- **速度匹配式跟随（不掉头）**：`_follow_velocity`（TRAVEL / 有前馈的 GUARD 共用）不再对槽位点做 `arrive()`。以锚点或保护对象速度为基准，把槽位误差分解到航向：沿航向落后则加速追（上限 0.6·max）；越过槽位则只把沿航速度降到 0 让锚点追上，只有超前超过 `TRAVEL_TURNAROUND_DIST = 420` 才允许掉头；横向误差单独按 `TRAVEL_LATERAL_GAIN` 修正。锚点停着时到位 26 px 内直接滑行。
- **侧滑偏航补偿（Crab-Angle Compensation）**：解决舰体无横移喷口时因大角度转弯产生的侧向惯性漂移。从期望速度中扣除 0.35 倍侧向漂移分量（`v_lat`），产生适度反漂移偏角；系数不宜更大，否则会和横向槽位修正互相打架。
- **低速启动自适应门限**：针对小期望速度及近距离入位阶段，动态缩减启动门限 `on_margin := minf(SPEED_ON, want_spd * 0.45)`，杜绝了低速区间由于期望速度小于硬编码死区造成的起步死锁。

### 15.5 验收场景与测试套件

- **可视化验收场景**：F6 `scene/test/npc_formation_nav.tscn`（S 型岩石墙 + 不规则白色矩形建筑、三艘飞船楔形编队、跟随相机、抵达后左上角 `ARRIVED`）。
- **自动化无头测试**：`scripts/test/npc_formation_check.gd`。验证项覆盖：
  1. `WEDGE` 编队几何偏移与左右间距合规性。
  2. 建筑受击闪白、HP 扣除与摧毁后碰撞关闭。
  3. 全编队在 90 秒内穿越复杂障碍物并顺利抵达终点（当前约 520 帧采样内抵达，比停走式锚点快约一倍）。
  4. 往返摇摆回归指标：锚点前进时成员「逆着锚点航向飞（速度 > 30 且与锚点速度点积 < 0）」的进入次数，每船 ≤ 2（起步占位允许 1 次）。修改前为 3–6 次/船。

### 15.6 护航编队（NpcEscort）

- **协调器**：`scripts/entity/ship/npc/npc_escort.gd`，模式对齐 `NpcFormation`：场景节点持有 `protectee_path` 与 `members`，`call_deferred` 后对成员 `set_escort(self, slot)` 并写入 `guard_target`。
- **无威胁**：N 个槽等分整圈，以 `orbit_speed_deg` 匀速转动（安德的游戏式环绕）。
- **有威胁**：槽位收到以最近敌船方向为中心、张角 `threat_arc_deg` 的弧上（默认 200°），`_form_blend` 平滑过渡；护卫插在保护对象与威胁之间挡弹。
- **半径**：`ring_radius <= 0` 时取 `max(guard_offset, 包围圆直径 × packing / (2 sin(π/n)))`。槽位落在保护对象碰撞形（圆/矩形/胶囊）外扩 `contour_inflate` 的轮廓上；圆船在 `ring_radius` 大于船体时仍是原来的圆环。
- **飞控**：`NpcGuardState` 写入槽位、前馈与轮廓 SDF（`contour_closest` / `normal` / `sdf`）。`NpcSteering` 沿外扩轮廓切向跟随：圈外擦边切入，进壳沿最近面法线推出，禁止穿心或穿长条船体。
- **单船 GUARD**：无 escort 时站位仍在「保护对象—威胁」方向，但落点改到外扩轮廓上。
- **验收**：F6 `scene/test/npc_escort_test.tscn`（橙色玩家船 `hull_tint`、五艘蓝色 `team_id=0` 护卫、三艘红色 aggressive 敌船）。Headless：`scripts/test/npc_escort_check.gd`。

