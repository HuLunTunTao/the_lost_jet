# NPC 飞船 AI 设计

日期：2026-09-02
状态：设计稿，待确认后实施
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

## 11. 文件清单（首版）

```
scripts/entity/ship/npc/
  npc_profile.gd          NpcProfile Resource
  npc_pilot.gd            状态机 + 组装
  npc_intent.gd
  npc_perception.gd
  npc_weapon_policy.gd
  npc_steering.gd
scripts/entity/ship/
  idle_pilot.gd           现 npc_pilot.gd 改名（连 .uid）
  weapon_loadout.gd       + preferred_range / max_range
  ship_loadout.gd         make_default() 补射程
  ship.gd                 _setup_pilot 分支、两个 export
resource/ship/npc/
  normal.tres  aggressive.tres  defensive.tres  coward.tres  guard.tres
resource/ship/default_ship_loadout.tres   补射程
scene/test/ship_loadout_test.tscn         6 艘 NPC 分挂不同 profile；1 艘 GUARD 保护另 1 艘
scripts/test/npc_pilot_check.gd           headless：拦截解、状态迁移阈值、武器选择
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
- 编队 / 呼叫支援：需要跨 NPC 协调层，超出本设计。
