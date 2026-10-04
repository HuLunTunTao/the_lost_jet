# Combat GDExtension

三平台的统一入口、工具链和验收经验见 [构建与测试指南](TESTING.md)。设备配置和单次运行日志不放在公开文档中。

本模块包含四个原生接口：

- `ProjectileDrawBuilder`：批量生成 MultiMesh 绘制数据。
- `ProjectileSimulation`：持有并批量模拟动能弹状态，接入现有伤害规则。
- `CombatCandidateQuery`：维护保留空间桶顺序的数值 ID 索引，接入 CombatRoster.collect_near。
- `NpcController`：完成感知、状态机、转向和四槽武器决策，通过 NpcPilot 输出 ShipCommand。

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

`ProjectileSimulation` 持有唯一弹体状态，接管寿命、分段移动、候选筛选、几何命中、即时伤害桥接与交换回收，直接从同一状态构建绘制输出。`ProjectilePool` 保留发射/统计/场景与表现接入；无 Ground 的节点弹、跟踪弹以及武器输入/伤害规则沿用脚本。

`COMBAT_PROJECTILE_BACKEND=script/native/auto` 独立选择模拟后端；auto 仅在 macOS 且类可用时原生，其他平台仍脚本，显式 native 必须加载成功。模拟开始后不得切换有活弹的后端。运行故障隔离后停止模拟与绘制，不将同一半帧交给脚本重试；前面已发生的伤害/回调副作用不回滚。索引准备的合法脚本路径/超范围返回 null，故障返回 -1，不能混淆。节点/目标跨回调通过 ObjectID 重新解析，命中增弹不持有容器元素引用；clear 在回调期间延迟到借用结束执行，重入 tick 拒绝并取消外层后续结算。

原生模拟绘制直接复用原生 draw core；`COMBAT_DRAW_BACKEND` 的脚本参考循环用于脚本模拟后端，原生模拟不导出一份实时脚本数组。检查用 kinetic_state 返回数值副本，set_kinetic_lifetime/clear_kinetic 是明确修改入口，不允许测试通过修改旧私有数组影响原生状态。

发射参数包提供位置、方向、阵营、伤害/类型、颜色、速度、发射者/宿主句柄与寿命；新增型号可复用这些参数，未实现的新运动/命中机制仍需扩展算法。归一化使用宿主内建数值函数以保留末位；不启用 fast-math。模拟不因绘制容量截断弹体数量。

聚合验收新增 projectile_state 核心、projectile_simulation_check 与 projectile_collision_contract_check；后者覆盖原脚本、细分探针、原生候选和完整模拟四种路径。projectile_simulation_benchmark 是 headless 规模诊断，不能用其数据替代正式战场前台性能。
