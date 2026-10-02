# Combat GDExtension

首个内核是 `ProjectileDrawBuilder`：把弹体位置、速度、颜色批量转换成 MultiMesh 绘制数据。弹体模拟与伤害继续由现有 ProjectilePool 管理。

`CombatCandidateQuery` 保存原空间桶顺序的数值 ID 索引，返回附近候选。现已接入正式 `CombatRoster.collect_near`：首次查询初始化，随后批量同步移除/追加操作；候选后的短段碰撞、伤害与回收仍执行原脚本。

## 构建

Python 3.9+、SCons 4+。本机优先 `mlpython3119`；其他机器使用其 Python 命令。Mac 用 Apple Clang，Windows 在 Visual Studio 开发者终端使用 MSVC，iOS 需要 Xcode SDK。

```sh
mlpython3119 native/combat/bootstrap.py
mlpython3119 native/combat/build.py --label debug platform=macos arch=arm64 target=template_debug compiledb=yes
mlpython3119 native/combat/build.py --label release platform=macos arch=arm64 target=template_release
```

绑定版本及 API 锁在 `dependency.json`，profile 裁剪至本模块所需的类。库、对象与 vendor 均不提交 Git；每个目标的对象目录独立。构建日志和墙钟时间自动写入 `.godot/perf_runs/cpp_draw/builds/`；耗时包含 SCons 扫描、编译、链接，不含 bootstrap 下载。

若选定 Python 缺少 SCons，本机构建器可借用 Homebrew 的纯 Python SCons 模块；其他环境可先安装 SCons 或传 `--scons-path /path/to/site-packages`。构建器仍使用原选定的 Python 解释器。

Windows 构建参数：`platform=windows arch=x86_64 target=template_debug`，发布换 `template_release`。需先生成对应 DLL 才能打开/导出项目，Godot 不会替你编译 C++。

iOS 静态库：`platform=ios arch=arm64 target=template_debug ios_simulator=no`；模拟器额外使用 `ios_simulator=yes`。真机和模拟器库不能互换。当前加载清单提供真机静态库路径与单独的 godot-cpp 绑定依赖；构建器将两份归档放入 `bin/`。静态归档本身不会自动包含绑定，不能只分发 combat 的 `.a`。模拟器的打包/XCFramework 与 Xcode 导出、签名、真机运行需按产品导出流程另外验证，不把库编译成功当作部署完成。可参考 [Godot 官方静态库与依赖配置示例](https://docs.godotengine.org/en/4.4/tutorials/scripting/gdextension/gdextension_cpp_example.html#compiling-the-plugin)。

## 选择后端

- `COMBAT_DRAW_BACKEND=script`：脚本参考路径。
- `COMBAT_DRAW_BACKEND=native`：必须加载原生构建器，失败时退出，不默默回退。
- 未设置：`auto`，有原生类则使用原生，否则使用脚本。库清单存在但二进制缺失时 Godot 仍会报告加载错误，应先构建。

候选后端另由 `COMBAT_CANDIDATE_BACKEND=script/native/auto` 选择。`auto` 仅在已验证的 macOS 且原生类可用时启用；Windows/iOS 在完成库加载与运行验收前继续使用脚本，显式 `native` 失败会退出。超出原生范围协议的合法查询保留完整脚本路径。

不将此选择暴露为游戏 UI。支持本机 Godot 4.7 API，single precision；内核按现有 float32 向量运算顺序执行。关闭异常与 fast-math；纯核心禁用 RTTI，绑定层保留 godot-cpp 内部所需支持。

## 验收与测量

```sh
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite checks
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite micro
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite scale
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite baseline
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite medium
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite long --runs 1
mlpython3119 scripts/test/run_cpp_draw_experiments.py --suite smoke --runs 1
mlpython3119 native/combat/measure_builds.py
mlpython3119 scripts/test/summarize_cpp_draw.py --plot
```

窗口驱动当前面向 macOS。Mac mini 通过 `--launch-services` 使用 `open -n -W` 启动独立前台游戏，并显式传递测试环境变量，避免 SSH 会话的 AppleScript 自动化权限问题。普通直接启动仍可按游戏 PID 在预热期前置；采样中不抢焦点，`window_run_valid=false` 时拒绝成绩。Windows 使用对应平台的窗口启动方式运行同样的测试脚本。

微测包含参数传递和结果回传，测试 0–16384 个绘制实例。独立场景 `scene/test/kinetic_draw_scale.tscn` 有两种诊断模式：`draw` 仅构建/提交，`full` 保留原弹体移动与宽阶段查询，但没有目标或命中；实际显示上限仍是 2048，不改变正式场景。此场景不能替代 Showcase 正式成绩。

`deferred_check_runner.gd` 在自动加载初始化后才加载 SceneTree 测试，避免旧 PlaneHud/JetPlane 提前解析 Global 的启动顺序问题。GL buffer readback 检查使用真实窗口，Dummy 渲染器的读回结果不能作为布局依据。

核心内存检查示例（输出放临时目录）：

```sh
clang++ -std=c++17 -Wall -Wextra -Wpedantic -fno-exceptions -fno-rtti -ffp-contract=off -fsanitize=address,undefined -g -I native/combat native/combat/core/projectile_draw.cpp native/combat/tests/projectile_draw_test.cpp -o /tmp/projectile_draw_test
/tmp/projectile_draw_test
```

格式工具锁定 clang-format 22.1.7，配置位于本目录。clang-tidy 使用生成的 `compile_commands.json`，只检查自有源码。

## 候选查询接口验收

```sh
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite checks
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite profile
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite interface --targets 150,600,2400
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite battle --launch-services
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite battle --span medium --launch-services
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite battle --span long --launch-services
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite smoke --launch-services
mlpython3119 scripts/test/summarize_cpp_collision.py --base .godot/perf_runs/cpp_collision_incremental --report AGENTS/plan/cpp_candidate_incremental_results
```

增量版本原始数据在 `.godot/perf_runs/cpp_collision_incremental/`；上一轮全量快照试点仍在 `.godot/perf_runs/cpp_collision_v2/`。窗口驱动目前仅面向 macOS。遵循根 AGENTS.md，在 Mac mini 的独立目录执行；本机可编译并传送原生库。A/B 必须在同一设备完成，不与其他设备成绩计算收益。双方绘制后端固定 native，战场对照只改变候选查询。细分探针采用测试子类与原方法哈希守卫，避免给正式 Pool 加计时分支；细分探针本身有明显开销，不能据其 FPS 判断收益。

快照字段为唯一非零的 int64 ID 与交错的 int32 格子 x/y；当前协议固定格长 256、查询 cell radius ≤64，超出范围明确失败。只按 dy/dx/桶内顺序输出整桶，不额外按精确距离或阵营裁剪。C++ 不保存 Node，脚本每次通过引擎 ObjectID 解析候选并检查存活。首次查询初始化索引，后续只同步实际变更。强制线性查询使用原脚本，正式 native 对照拒绝这种回退。

微测包括首次初始化、每批查询中的重分桶/增量维护、跨语言返回和对象解析。脚本是实体与空间桶的唯一权威：按实际 `_grid_remove/_grid_append` 顺序打包 ID、格子与操作，C++ 完整校验批次后提交。换队仍会移除后追加，保留桶序；移动和死亡在下一查询前可见。未查询期间日志达到 `max(4096, 4×当前成员数)` 时释放缓存，下次查询从权威桶初始化，不限制实体或命中数量。

纯核心内存检查：

```sh
clang++ -std=c++17 -Wall -Wextra -Wpedantic -fno-exceptions -fno-rtti -ffp-contract=off -fsanitize=address,undefined -g -I native/combat native/combat/core/combat_candidate_index.cpp native/combat/tests/combat_candidate_index_test.cpp -o /tmp/combat_candidate_index_test
/tmp/combat_candidate_index_test
```

Mac 使用 Homebrew clang-tidy 时，需补充 Apple Clang 隐式使用的 SDK/标准库路径。例如本机命令（其他 Xcode 安装位置需替换）：

```sh
/opt/homebrew/opt/llvm/bin/clang-tidy -p native/combat \
  '-checks=-*,clang-analyzer-*,bugprone-*,performance-*' \
  --extra-arg=-isysroot \
  --extra-arg=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
  --extra-arg=-isystem/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include/c++/v1 \
  native/combat/core/projectile_draw.cpp native/combat/godot/projectile_draw_builder.cpp native/combat/godot/register_types.cpp
```

## NPC 决策

`NpcController` 在一次 `poll` 中运行感知、Idle/Attack/Flee/Guard/Return/Travel 状态、转向、四槽武器选择与开火决策。`NpcPilot` 选择后端并写入同一个 `ShipCommand`，执行端依然是现有 Ship/Weapon。共享 CombatRoster、导航网格和编队/护航组织提供世界数据，不复制成第二套世界。参数继续从 NpcProfile/WeaponLoadout 读取；新增舰船或现有 Kind 的武器通常只改资源。新增决策规则或发射 Kind 需要同步修改原生策略及脚本参考并跑差分。

`COMBAT_NPC_BACKEND=script/native/auto` 独立选择 NPC 后端。默认 auto 在已验收的 macOS arm64 且类存在时使用 native；Intel macOS、Windows/iOS 运行验收完成前使用 script。强制 native 不可用或调用失败会退出，不能以静默回退完成测评。脚本决策类保留作回归参考，native 不逐阶段调用它们；读取内部状态使用 `NpcPilot.native_inspect()`，旧 `state_machine/perception` 字段仅脚本后端可用。

主线程运行，目标/武器/网格跨帧只存 ObjectID，使用时解析；不保存场景节点裸指针。配置是资源，决策状态由控制器独占，命令由 Pilot 持有。保留原决策频率、随机相位、冷却、命中响应和即时执行顺序；未降低 AI 频率或改变战场规模。

以下命令在 Mac mini 独立测试目录运行。正式性能使用 template_release 扩展；官方调试宿主按清单选择 debug 文件名时，仅在独立性能目录将 release 产物复制成该加载文件名，并记录实际库 SHA256；不可据文件名把 debug 产物当成 release。窗口 A/B 固定绘制及候选后端 native，只切换 NPC；每档默认三组独立进程交错运行，失焦成绩拒绝。

```sh
COMBAT_NPC_BACKEND=native CPP_DRAW_TEST_SCRIPT=res://scripts/test/npc_native_contract_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --path . -s res://scripts/test/deferred_check_runner.gd
python3 scripts/test/run_cpp_collision_experiments.py --suite npc-battle --span short --launch-services
python3 scripts/test/run_cpp_collision_experiments.py --suite npc-battle --span medium --launch-services
python3 scripts/test/run_cpp_collision_experiments.py --suite npc-battle --span long --launch-services
```

差分在同一场景、同一输入与随机流下覆盖四种性格、两种攻击风格、六种状态、战机/巡洋舰配装、建筑、轮廓变化、导航和释放重建目标，并比较命令、状态、选槽与随机流；另检验非法类型/长度/时间步/非有限值/枚举的拒绝行为。既有 `npc_pilot_check` 的三个私有缓存检查临时使用脚本参考，双舰实战部分使用指定后端，原生私有状态由差分覆盖。

本机可以编译专用 ASan/UBSan 扩展，再传至远程独立目录；不能覆盖正式性能目录的库：

```sh
mlpython3119 native/combat/build.py --label npc_asan platform=macos arch=arm64 target=template_debug sanitizers=address,undefined
```

产物为 `bin/libcombat.macos.template_debug.arm64.asan.dylib`，自有对象缓存独立于正常构建。在专用目录将其复制为清单要求的正常库名，并在导入资源和运行 Godot 时均预加载 Xcode 对应的 `libclang_rt.asan_osx_dynamic.dylib`：设置 `DYLD_INSERT_LIBRARIES`、`ASAN_OPTIONS=detect_leaks=0:halt_on_error=1`、`UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1`。验收同时设置 `NPC_REQUIRE_SANITIZERS=1`，防止误用正常库。检测覆盖自有扩展源码，普通 Godot 与预编译绑定没有因此全部获得检测；关闭泄漏检查不代表整个宿主无泄漏。该库不能用于正式性能成绩。

编队集成对照可用 `NPC_CHECK_SEED=1 COMBAT_NPC_BACKEND=native CPP_DRAW_TEST_SCRIPT=res://scripts/test/npc_formation_deterministic_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path . -s res://scripts/test/deferred_check_runner.gd`；后端换 script、种子换 2/3 作对照。该验收按实际模拟时间检查 90 秒到达，沿用原编队路径与反向次数阈值。旧 `npc_formation_check` 在无帧限制、time_scale=6、16 秒墙钟截止的跑法下两端均可能超时，不能以重试隐藏；固定步进是验收配置，不用于正式性能计分。
