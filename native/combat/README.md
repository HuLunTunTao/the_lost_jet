# Combat GDExtension

三平台的统一入口、工具链和验收经验见 [构建与测试指南](TESTING.md)。设备配置和单次运行日志不放在公开文档中。

本模块当前注册六个原生接口。已有主路径和未收尾的跟踪弹实验共用同一构建；注册成功不代表该方案默认启用或已完成各平台验收。

| 接口 | 职责 | 接入方式 |
|---|---|---|
| `ProjectileDrawBuilder` | 生成 MultiMesh 绘制数据 | 绘制后端；原生动能模拟也复用其纯计算核心 |
| `ProjectileSimulation` | 动能弹状态、移动、命中及即时伤害桥接 | `COMBAT_PROJECTILE_BACKEND` |
| `CombatCandidateQuery` | 保留空间桶顺序的数值 ID 索引 | `COMBAT_CANDIDATE_BACKEND` |
| `NpcController` | 完整 NPC 决策，输出 ShipCommand | `COMBAT_NPC_BACKEND` |
| `HomingMissileBody` | 逐节点跟踪弹物理更新 | `COMBAT_MISSILE_BACKEND=native/auto` 的原生路径 |
| `MissileSimulation` | 跟踪弹连续槽位、共用碰撞代理和批量绘制 | 显式 `COMBAT_MISSILE_BACKEND=batch` 实验路径 |

## 目录与模块边界

| 位置 | 内容 |
|---|---|
| `core/` | 不依赖 Godot 的候选索引、动能弹状态、绘制计算；`circle_sweep.*` 为圆形 CCD 实验核心 |
| `godot/npc/` | NPC 控制、武器策略、转向及内部状态 |
| `godot/shared/` | 共用对象/几何适配（`combat_support.*`）与固定接口名称（`interface_names.*`） |
| `godot/projectile/` | 动能弹模拟和绘制适配 |
| `godot/candidate/` | 共用候选索引的 Godot 接口 |
| `godot/missile/` | 逐节点跟踪弹原生后端 |
| `godot/missile/experimental/` | batch 及可选 CCD/目标缓存实验；仍显式编入运行库，但需实验开关启用 |
| `godot/register_types.cpp` | 扩展初始化、类型注册与名称表清理 |
| `tests/` | 纯 C++ 核心测试；场景/接口回归仍在项目 `scripts/test/` |
| 根目录的 Python、SConstruct、JSON 与 `.gdextension` | 构建、依赖、检查及库加载入口 |
| `vendor/`、`build/`、`bin/`、`.cache/`、编译数据库 | 第三方依赖与生成内容，均不提交；`bin/` 同时是引擎加载库的位置 |

源码保持 `core/godot/tests` 分层，Godot 适配层按模块组织。SConstruct 显式枚举源码目录，check.py 递归检查三层自有源码，新增模块时须同步构建目录清单。实验目录用于说明当前代码状态，不代表已从运行库剥离；后续设计取舍应使用独立提交/分支处理。

`shared/` 中辅助函数仍保留历史 `npc` 命名空间，供 NPC 与两类弹体共同调用；本轮目录整理不改 C++ 接口语义。Godot 扩展类名、`combat.gdextension` 和 `bin/` 路径保持稳定。

舰船、武器、导航与编队继续使用现有系统。参数来自 NpcProfile、ShipLoadout 和 WeaponLoadout；新增舰船或已有 Kind 的武器通常只修改资源，新增决策规则或发射 Kind 需同步原生与脚本参考并跑差分。

## 构建

需要 Python 3.9+、SCons 4+。以下 `python3` 指安装了构建依赖的选定解释器。macOS 使用 Apple Clang，Windows 使用 Visual Studio 开发者终端中的 MSVC，Linux 使用 GCC/G++ 或 Clang，iOS 需要 Xcode SDK。

```sh
python3 native/combat/bootstrap.py
python3 native/combat/build.py --label debug platform=macos arch=arm64 target=template_debug compiledb=yes
python3 native/combat/build.py --label release platform=macos arch=arm64 target=template_release
```

Windows 参数为 `platform=windows arch=x86_64`。iOS 真机参数为 `platform=ios arch=arm64 ios_simulator=no`，模拟器设 `ios_simulator=yes`；真机与模拟器产物不能互换。发布构建使用 `target=template_release`。Godot 不会自动编译扩展，打开或导出前需生成对应平台的库。

绑定 commit、目标 API 和格式工具版本锁在 `dependency.json`，构建 profile 裁剪至模块所需的类。统一 C++17、single precision，关闭异常、fast-math 和浮点融合；纯核心禁用 RTTI，绑定层保留 godot-cpp 所需支持。平台、架构、target 与 sanitizer 的对象缓存分开。

库在 `bin/`，加载路径由 `combat.gdextension` 决定。iOS 构建同时生成 combat 与 godot-cpp 两份静态归档，两者均需参与链接；模拟器打包、Xcode 导出、签名和真机运行需单独验收。

库、vendor、对象与生成的编译数据库不提交。`build.py` 将完整命令、日志和墙钟耗时写入 `.godot/perf_runs/cpp_draw/builds/`；耗时包括 SCons 扫描、编译和链接，不含 bootstrap 下载。SCons 不在解释器搜索路径时可传 `--scons-path /path/to/site-packages`。

## 后端与失败契约

`COMBAT_DRAW_BACKEND`、`COMBAT_CANDIDATE_BACKEND`、`COMBAT_NPC_BACKEND` 分别选择 `script`、`native` 或 `auto`，不暴露为游戏 UI。

- `script` 使用参考实现。
- `native` 要求原生能力可用；调用失败明确报错并退出 2，不能以静默回退通过验收。
- `auto` 按平台策略选择。绘制在类可用时使用原生；候选查询当前仅在 macOS 自动使用原生，NPC 当前仅在 macOS arm64 自动使用原生。其他平台可显式指定 native 做独立验收。

运行期绘制失败清空可见实例并隔离此池绘制，不改变弹体模拟或伤害。NPC 初始化或运行失败隔离故障驾驶员，输出无推力、无开火的中性命令，不切换到没有状态交接协议的脚本。两者的 active backend 返回 `disabled`，故障按实例限频并记录原因。

NPC 入口拒绝不修改命令、配置缓存、时钟或 RNG。晚期拒绝不留下原生写入的部分命令，但已推进的状态、RNG 与脚本回调世界副作用不回滚；不能直接脚本重试。`get_last_error()` 区分 `invalid_input`、`not_ready`、`output_changed`、`output_failure`，成功返回空串。

NPC 热路径的固定属性、方法和类型名称由 `npc::Symbols` 复用 `StringName`。名称表在扩展 SCENE 初始化时创建、终止时显式释放；只供主线程模块内部使用。新增接口直接添加具名字段及其原始名称，不维护平行的枚举/数组下标。属性值、脚本继承链和对象存活仍按原顺序即时读取；不得把名称复用扩成未定义失效规则的世界状态缓存。

候选查询区分 `not_ready`、`invalid_input`、`unsupported_range` 和 `output_failure`；增量更新另区分输入协议错误与 `index_error`。合法超范围查询当次执行完整脚本路径，不永久禁用原生；非法输入停止本次操作。auto 索引故障隔离原生后从权威脚本桶查询，强制 native 仍失败退出。

## 数据与生命周期

纯核心位于 `core/`，Godot 适配位于 `godot/`，核心测试位于 `tests/`。保持现有数值精度、更新时钟、随机流、候选顺序、即时伤害与死亡可见性。

对象访问在主线程执行。跨帧保存 ObjectID，使用前解析并检查类型、存活及待删除状态；Variant 对象使用 validated 转换，脚本回调后重新解析。临时 Resource/RefCounted 在借用期间保留 Variant/Ref；不持久缓存场景节点裸指针。原生私有状态通过 NpcPilot.native_inspect() 读取。

候选快照使用唯一非零 int64 ID 和交错 int32 格子 x/y。格长为 256，原生查询 cell radius ≤64，按 dy/dx/桶内顺序返回整桶，不额外裁剪距离或阵营。脚本是实体和空间桶的权威所有者，按实际 REMOVE/APPEND 顺序同步变更；C++ 校验整批后提交，拒绝不会产生半更新或幽灵候选。

高频查询可用 `query_into(from, radius, out: Array[int])` 复用调用者输出，返回整数状态：0 成功、1 未初始化、2 非法输入、3 超范围、4 输出不可写或扩容失败。成功覆盖输出（空结果也会清空），拒绝保留原内容；只读数组或其他元素类型不接受。`query()` 保留原 Dictionary/PackedInt64Array 快照接口，旧库仍可使用。CombatRoster 解析对象存活期间若脚本重入查询，会使用独立快照，避免覆盖外层借用的缓冲；候选顺序及即时死亡可见性保持不变。

未查询期间更新日志达到 `max(4096, 4×当前成员数)` 时释放缓存，下次查询从权威桶初始化，不限制实体或命中数量。超范围脚本查询按 y/x 排序访问占用桶，避免枚举海量空格。

## 检查

`check.py` 默认只运行静态检查。clang-format/clang-tidy 固定 22.1.7，格式配置在 `.clang-format`；tidy 使用生成的 compile_commands.json，只检查自有源码。

```sh
python3 native/combat/check.py --checks static
python3 native/combat/check.py --checks core --device-label test-device
python3 native/combat/check.py --checks core --sanitizers --device-label test-device
python3 native/combat/check.py --checks godot window --device-label test-device --godot /path/to/godot
```

工具不在 PATH 时用 `--clang-format`、`--clang-tidy` 或 `--compiler` 指定。`--checks build` 使用当前 Python 调用构建器，`--build-target` 选择 target。工具缺失为 UNAVAILABLE，总状态 INCOMPLETE 并非零退出；保留告警为 PASS_WITH_FINDINGS。结果 manifest 记录设备、源码/库 SHA、命令、耗时、退出码和诊断。

核心测试在 NDEBUG 下仍执行，并验证故意失败的退出 1。Godot 套件覆盖同输入命令/状态/选槽/RNG 差分、非法边界、对象释放及回调释放、失败隔离、名册、动能弹、三种子护航/编队和严格故障退出。

自动入口使用 deferred_check_runner.gd，在 autoload 初始化后加载测试，避免 Global 提前解析。单项通过 `CPP_DRAW_TEST_SCRIPT=res://scripts/test/<check>.gd` 选择；护航/编队确定性入口传 `NPC_CHECK_SEED=1/2/3` 和 `--fixed-fps 60`。护航按模拟秒计量，清场覆盖护盾和 HP 并检查真实死亡，不放宽距离、挡弹与脱队阈值。

扩展 sanitizer 验收需先构建插桩产物，在独立副本将其放到加载清单入口，再传 `--checks godot --sanitizers --asan-runtime /path/to/asan-runtime`。工具不自动交换库，NPC_REQUIRE_SANITIZERS 标记会检查实际插桩能力。macOS 官方宿主还需在导入和运行时预加载对应 ASan runtime；具体设置取决于工具链。仅自有扩展受插桩，不代表宿主和预编译绑定全部被检测。关闭泄漏检测不构成无泄漏证明；sanitizer/debug 数据不能用于正式性能成绩。Windows 的核心 ASan+UBSan 组合及 sanitizer 窗口尚未配置，入口明确标记不可用。

## 性能测量

正式协议见 [性能说明](../../docs/performance/README.md)。脚本与原生在同一设备、同配置下交错运行；使用 template_release，并核实宿主实际加载库的 SHA，不以文件名推断优化级别。窗口失焦或零绘制帧拒绝计分。

测量入口：

```sh
python3 scripts/test/run_cpp_draw_experiments.py --suite checks
python3 scripts/test/run_cpp_draw_experiments.py --suite micro
python3 scripts/test/run_cpp_draw_experiments.py --suite scale
python3 scripts/test/run_cpp_collision_experiments.py --suite checks
python3 scripts/test/run_cpp_collision_experiments.py --suite interface --targets 150,600,2400
python3 scripts/test/run_cpp_collision_experiments.py --suite battle --span short --launch-services
python3 scripts/test/run_cpp_collision_experiments.py --suite npc-battle --span short --launch-services
python3 native/combat/measure_builds.py
```

窗口驱动目前面向 macOS；`--launch-services` 适用于碰撞/NPC 驱动，经 LaunchServices 启动并传递环境变量。其他平台需使用对应窗口启动方式。候选 A/B 固定绘制后端，NPC A/B 固定绘制和候选后端，仅切换待测模块。

微测包含跨语言传参、结果回传及索引维护。kinetic_draw_scale 的 draw/full 模式和细分探针仅用于归因，不能替代正式战场成绩；探针本身有开销。

## 应用与自动检查退出

RuntimeCleanup.cleanup_tree 取消预热、关闭池和音频创建入口，释放脱树爆炸实例及缓存，然后按帧尾删除场景。等待音频播放对象弱引用失效，最多 2 秒；超时按失败处理。窗口关闭由 SceneManager.request_quit 接入，普通换场景不调用应用级 shutdown。

SceneTree 自动检查继承 automated_check_tree.gd，通过 finish_check(code) 结束，结束前断开持续采样回调。strict native 故障保持立即退出 2。Agent 启动测试时传 AUTOMATED_TEST_MUTE_AUDIO=1，只静音 Master，不改变音频驱动；编辑器/F6 不传此标记时仍有声音。

正常用例必须同时满足业务成功标记、runtime_cleanup: OK 和无 ObjectDB/资源/RID 残留，单数及复数诊断均计入。故意失败用例单独验收预期退出码，不将退出 0 等同于成功。窗口验收验证左右瞄准，并持续检查失焦及最小化；必须在实际交互桌面运行，不能仅凭启动时的 focus 标记判断前台状态。

Agent 的设备选择、SSH 地址、解释器路径、独立副本位置和验收证据由根 AGENTS.md 及 AGENTS/remote_testing.md 管理，不在本文件维护。


## 动能弹模拟后端

`ProjectileSimulation` 持有唯一弹体状态，接管寿命、分段移动、候选筛选、几何命中、即时伤害桥接与交换回收，直接从同一状态构建绘制输出。`ProjectilePool` 保留发射/统计/场景与表现接入；无 Ground 的动能节点弹以及武器输入/伤害规则沿用脚本；跟踪弹后端见下文。

`COMBAT_PROJECTILE_BACKEND=script/native/auto` 独立选择模拟后端；auto 仅在 macOS 且类可用时原生，其他平台仍脚本，显式 native 必须加载成功。模拟开始后不得切换有活弹的后端。运行故障隔离后停止模拟与绘制，不将同一半帧交给脚本重试；前面已发生的伤害/回调副作用不回滚。索引准备的合法脚本路径/超范围返回 null，故障返回 -1，不能混淆。节点/目标跨回调通过 ObjectID 重新解析，命中增弹不持有容器元素引用；clear 在回调期间延迟到借用结束执行，重入 tick 拒绝并取消外层后续结算。

原生模拟绘制直接复用原生 draw core；`COMBAT_DRAW_BACKEND` 的脚本参考循环用于脚本模拟后端，原生模拟不导出一份实时脚本数组。检查用 kinetic_state 返回数值副本，set_kinetic_lifetime/clear_kinetic 是明确修改入口，不允许测试通过修改旧私有数组影响原生状态。

发射参数包提供位置、方向、阵营、伤害/类型、颜色、速度、发射者/宿主句柄与寿命；新增型号可复用这些参数，未实现的新运动/命中机制仍需扩展算法。归一化使用宿主内建数值函数以保留末位；不启用 fast-math。模拟不因绘制容量截断弹体数量。

聚合验收新增 projectile_state 核心、projectile_simulation_check 与 projectile_collision_contract_check；后者覆盖原脚本、细分探针、原生候选和完整模拟四种路径。projectile_simulation_benchmark 是 headless 规模诊断，不能用其数据替代正式战场前台性能。


### 跟踪弹物理后端

`COMBAT_MISSILE_BACKEND=script/native/auto` 选择跟踪弹物理更新。`HomingMissileBody` 由引擎逐节点物理回调驱动；资源、锁定/发射、范围伤害与爆炸表现仍复用现有脚本。跨帧目标使用ObjectID，脚本类型缓存用Ref<Script>且随目标/脚本身份变化失效，回调后重新检查目标与本弹。原生适配脚本没有逐帧GDScript→C++包装调用。

`COMBAT_MISSILE_LOGIC_OPTIMIZED=0` 保留原样数学/类型解析用于对照，显式1启用角度直接计算和脚本类型缓存（实验开关，默认0；尚无稳定额外收益）；两种模式保持原物理时钟、移动后到期、近炸边界与即时伤害顺序。auto的平台白名单仅macOS，Windows/iOS仍script；显式native缺失绑定时拒绝运行。`homing_missile_native_check` 对照两个原生模式的轨迹、碰撞、近炸、目标释放/回调及脚本切换，`missile_weapon_check`覆盖完整锁定/齐射/命中链。

`COMBAT_MISSILE_BACKEND=batch` 显式启用实验列表后端。`MissileSimulation` 保存唯一权威连续状态、ObjectID目标/发射者和带代际句柄，按出生顺序更新、稳定退役并复用槽位。一个场景树拥有的隐藏运动代理复用引擎4px圆形碰撞；三个动画帧分别MultiMesh提交，图集UV保持原裁切，容量不足扩容。伤害由当次detonated事件即时结算，回调扩容不持有容器引用。born_frame保持当帧生成弹的首次物理更新边界；clear/detach后旧句柄失效。

`COMBAT_MISSILE_BLAST_INDEX=1` 单独启用爆炸广相，默认0。复用现有CombatRoster/CombatCandidateQuery增量索引，在原ships遍历顺序下过滤；dirty目标保守纳入，递归查询造成空间版本变化时恢复线性尾部，不缓存跨回调伤害结果。不改变其他范围查询消费者。

批量弹没有逐弹物理实体或homing_missile节点；物理层搜索/Area检测弹体的消费者需要适配列表接口。当前飞船和武器的碰撞查询排除弹体层；auto仍选择逐节点参考后端，批量实验不能代替未适配消费者的平台验收。`missile_batch_check`覆盖精确轨迹、出生时钟、实际碰撞、代际/扩容、目标释放与回调清理、武器接入及动画buffer；`missile_blast_index_check`覆盖伤害顺序、回调移动/死亡/增员与递归查询。

#### 实验圆形连续碰撞

在 batch 后端同时设置 `COMBAT_MISSILE_MOTION=circle_ccd` 与 `COMBAT_MISSILE_CCD_TRUST_NODE_WORLD=1`，才启用圆形CCD原型；默认仍调用共享代理的 `move_and_collide`。其他后端不使用此开关。`get_motion_stats(reset)` 导出实际原生/引擎运动次数、回退、快照及候选数量，验收必须证明原生路径真正运行。

纯计算核心 `circle_sweep` 求扫掠圆的最早接触，半径为目标物理圆半径加弹半径4与接触余量0.08；多目标按接触时间排序，同时间按ObjectID。这是一项新的碰撞契约，不能宣称与Godot的恢复、safe_margin、接触排序或战斗轨迹逐位等价。发射者排除（待删除owner的资格与引擎一致）、友军物理阻挡、到期/近炸时钟及当次伤害结算仍保留。引擎运动代理暂时保留，用于回退及一致的Node2D变换缓存更新。

`MissileCircleWorld` 从场景树物理体派生只读形状快照，复用候选索引算法，并非替换CombatRoster或建立第二份可写战斗状态。快照读取PhysicsServer中的实际物理变换，每物理tick更新，节点增删、未知目标回调及引爆回调后失效；跨帧只持ObjectID。仅等比正交变换的圆直接计算；路径附近的矩形、胶囊、多边形、单向形状、初始重叠或非法数据回退整个运动步骤。未知形状或Node形状计数与Server不符，使整个快照回退。

可信世界开关要求可碰撞物理体全部由场景树CollisionObject2D及其shape owner管理；不能覆盖独立PhysicsServer创建的body，也不支持绕过Node API单独修改Server的layer、形状或形状变换。目标回调只信任当前Ship、BattlecruiserShip、SpaceStation和StationTurret脚本路径；新增或修改这些脚本中的存活/半径回调必须重新核对其副作用。其他目标脚本使用引擎路径。未经完整世界登记、碰撞语义验收及各平台测试，不将此原型纳入auto。

`circle_sweep_test`覆盖高速、切线、初始重叠、非法数值及长距离小圆；`missile_circle_ccd_check`覆盖实际圆形最早命中、发射者排除、友军阻挡、重叠/矩形回退、即时回调后的物理变换刷新与额外Server形状检测。精确旧行为差分仍由默认引擎路径的 `missile_batch_check` 执行。

#### 实验共享目标读取

`COMBAT_MISSILE_BATCH_CACHE=1` 在batch同步更新内复用同一目标的存活、位置和惰性读取的船体半径，默认0；可以独立用于引擎运动或圆形CCD。固定512槽数值缓存通过完整ObjectID与epoch核验，冲突回到原查询，不限制活弹数量。每次advance、即时伤害回调、未知目标脚本回调或未知碰撞体属性访问后失效；即使命中缓存，每弹仍检查目标存在和待删除状态，不保存Node指针或跨帧数值快照。

仅复用已核对的四个目标脚本路径中的纯读取，未知脚本仍沿用原调用链。内部运动代理不能挂接会修改目标的外部脚本/同步变换通知作为游戏规则；新增或修改纯读取方法需要复审失效契约，不以脚本路径相同替代代码核对。半径仍在原近炸阶段才获取，不改变运动/寿命时钟、伤害顺序或数学精度。get_motion_stats增加target_cache_enabled/hits/misses，验收需证明实际命中缓存。

`missile_target_cache_check` 对照cache0/1的64×6精确状态，覆盖每次step刷新和即时移动、死亡、释放、半径变化、未知脚本改动其他目标后的失效。它与旧batch、圆形CCD检查共同维护；单独缓存不要求采用新碰撞规则。
