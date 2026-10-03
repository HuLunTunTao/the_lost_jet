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
- 未设置：`auto`，有原生类则使用原生，否则使用脚本。运行中原生绘制失败时清空可见实例并隔离此池的绘制，不改变弹体模拟/伤害，也不重试同一输入；`active_draw_backend()` 返回 `disabled`。库清单存在但二进制缺失时 Godot 仍会报告加载错误，应先构建。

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

`COMBAT_NPC_BACKEND=script/native/auto` 独立选择 NPC 后端。默认 auto 在已验收的 macOS arm64 且类存在时使用 native；Intel macOS、Windows/iOS 运行验收完成前使用 script。强制 native 不可用或调用失败会退出，不能以静默回退完成测评。auto 的初始化或运行调用失败会隔离故障驾驶员，输出无推力、无开火的中性指令；`active_decision_backend()` 返回 `disabled`，保留最后故障及次数，每个实例只报告一次。原生与脚本没有运行状态交接协议，故不在运行失败后立即切换脚本。脚本决策类保留作回归参考，native 不逐阶段调用它们；读取内部状态使用 `NpcPilot.native_inspect()`，旧 `state_machine/perception` 字段仅脚本后端可用。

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

新增生命周期检查 `npc_native_lifetime_check.gd` 直接调用原生 `poll`，不先运行脚本清理目标。覆盖已释放/待删除护卫目标、死亡建筑复活、护航回调释放目标或删除自身、失效编队/护航组、武器槽与武器释放、导航回调删除网格、Ground 退出。运行命令（Mac mini 独立目录）：

```sh
AUTOMATED_TEST_MUTE_AUDIO=1 COMBAT_NPC_BACKEND=script CPP_DRAW_TEST_SCRIPT=res://scripts/test/npc_native_lifetime_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --path . -s res://scripts/test/deferred_check_runner.gd
```

此处 `COMBAT_NPC_BACKEND=script` 仅为测试夹具建立脚本 Pilot；检查显式实例化并调用 `NpcController`。可在命令末尾添加 `-- --lifetime-case=guard_freed` 单独复现释放后调用。检测构建设置 `NPC_REQUIRE_SANITIZERS=1`，测试会核验扩展标记。待删除 Node 不再作为原生目标；失效组织属性清空，已毁建筑仍保留引用供复活后恢复守卫。

产物为 `bin/libcombat.macos.template_debug.arm64.asan.dylib`，自有对象缓存独立于正常构建。在专用目录将其复制为清单要求的正常库名，并在导入资源和运行 Godot 时均预加载 Xcode 对应的 `libclang_rt.asan_osx_dynamic.dylib`：设置 `DYLD_INSERT_LIBRARIES`、`ASAN_OPTIONS=detect_leaks=0:halt_on_error=1`、`UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1`。验收同时设置 `NPC_REQUIRE_SANITIZERS=1`，防止误用正常库。检测覆盖自有扩展源码，普通 Godot 与预编译绑定没有因此全部获得检测；关闭泄漏检查不代表整个宿主无泄漏。该库不能用于正式性能成绩。

编队集成对照可用 `NPC_CHECK_SEED=1 COMBAT_NPC_BACKEND=native CPP_DRAW_TEST_SCRIPT=res://scripts/test/npc_formation_deterministic_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path . -s res://scripts/test/deferred_check_runner.gd`；后端换 script、种子换 2/3 作对照。该验收按实际模拟时间检查 90 秒到达，沿用原编队路径与反向次数阈值。旧 `npc_formation_check` 在无帧限制、time_scale=6、16 秒墙钟截止的跑法下两端均可能超时，不能以重试隐藏；固定步进是验收配置，不用于正式性能计分。

## 原生故障边界

`NpcController.get_last_error()` 返回空串（成功）、`invalid_input`（入口拒绝）、`not_ready`（未 setup）、`output_changed`（回调使输出对象/数组失效）或 `output_failure`（非有限输出）。错误码在热路径用枚举记录，仅读取诊断时转换为字符串。

入口拒绝不写命令、配置缓存、决策时钟或 RNG。晚期拒绝不留下原生写入的部分命令；已推进的决策状态/RNG及脚本回调世界副作用不回滚。不能对晚期失败直接脚本重试。普通 auto 驾驶员隔离后停止继续 poll，四槽 fire/held 清零并恢复四槽长度；强制 native 退出码为 2。绘制故障另由池隔离，只清空可见实例；强制 native 仍退出，auto 不把坏输入交给脚本。候选查询返回 `ok`、`not_ready`、`invalid_input`、`unsupported_range` 或 `output_failure`；增量更新通过 `get_last_error()` 区分输入协议错误与 `index_error`。非法查询停止当前操作，合法超范围当次脚本回退；索引故障在 auto 隔离后从权威脚本桶完整查询，强制 native 退出 2。CombatRoster 内部使用 FALLBACK/HANDLED/REJECTED 三态，避免把非法停止当成需要脚本重试。

候选索引公开 append 拒绝零 ID 与重复 ID，更新先在涉及的桶副本完成整批校验再提交；拒绝不改索引，桶内顺序保持。合法超大脚本查询按 y/x 排序访问占用桶，避免将巨大 cell radius 转为整数或枚举海量空桶。此路径仍返回整桶候选，不增加精确距离过滤。

在 Mac mini 独立目录运行故障注入验收：

```sh
AUTOMATED_TEST_MUTE_AUDIO=1 CPP_DRAW_TEST_SCRIPT=res://scripts/test/npc_native_failure_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --path . -s res://scripts/test/deferred_check_runner.gd
```

此测试显式选择夹具后端，验证无效 Profile/命令/时间步/home、回调清空输出数组、auto 初始化及运行故障隔离、绘制模拟保持；末尾添加 `-- --forced-npc` 或 `-- --forced-draw` 时，子进程必须退出 2，不能以 OK/退出 0 作为通过。晚期失败单项用 `-- --late-only`。

候选安全契约测试（在 Mac mini 独立目录）：

```sh
AUTOMATED_TEST_MUTE_AUDIO=1 CPP_DRAW_TEST_SCRIPT=res://scripts/test/candidate_native_safety_check.gd /Applications/Godot/Godot.app/Contents/MacOS/Godot --headless --path . -s res://scripts/test/deferred_check_runner.gd
```

末尾添加 `-- --forced-candidate` 时非法查询须退出 2。核心 `combat_candidate_index_test` 使用显式失败检查，`-DNDEBUG` 不关闭检查；传入 `--force-fail` 时须退出 1。未完全插桩的普通引擎不能作为 sanitizer 覆盖证明。

## 聚合检查入口

`check.py` 默认只做静态检查。使用选定的 Python 环境运行；format/tidy 固定 22.1.7，缺失工具记录 UNAVAILABLE，总状态 INCOMPLETE 并非零退出。告警保留在日志及 warning_lines，总状态 PASS_WITH_FINDINGS，不代表零告警。

```sh
mlpython3119 native/combat/check.py --checks static --clang-format /opt/homebrew/opt/llvm/bin/clang-format --clang-tidy /opt/homebrew/opt/llvm/bin/clang-tidy
```

Agent 的运行检查仍通过 SSH 在 Mac mini 独立目录执行：

```sh
/opt/anaconda3/envs/machine_learning_remote/bin/python native/combat/check.py --checks core --device-label mac-mini-m4
/opt/anaconda3/envs/machine_learning_remote/bin/python native/combat/check.py --checks core --sanitizers --device-label mac-mini-m4
/opt/anaconda3/envs/machine_learning_remote/bin/python native/combat/check.py --checks godot window --device-label mac-mini-m4 --godot /Applications/Godot/Godot.app/Contents/MacOS/Godot
```

扩展 sanitizer 检查需要先将插桩产物放到扩展清单使用的库入口，再传 `--checks godot --sanitizers --asan-runtime <Xcode ASan dylib 路径>`；工具不自动替换库。检测用例确认实际插桩标记，普通未插桩库不能通过此门禁。Windows 核心入口按 MSVC /std:c++17 分支生成命令；ASan+UBSan 组合尚未配置，明确标记不可用，不能把 macOS 结果当成 Windows 验收。

`--checks build` 使用当前 Python 调用 build.py；`--build-target` 选择 debug/release。每次写入独立 manifest.json 与逐项日志，记录设备标签、源码/库 SHA、命令、耗时、退出码、成功标记与工具不可用情况。两项核心测试都使用显式失败检查，并验证 --force-fail 的退出 1 及 FAIL 标记。

护航检查现在按模拟秒计量，使用正常时间尺度。固定种子入口为 npc_escort_deterministic_check，启动器必须传 --fixed-fps 60；清场伤害覆盖护盾与 HP，并检查敌舰确实死亡。距离/挡弹/脱队阈值保留。无威胁的护航阶段按速度误差推进，以舰船真实推进能力限制接近/转弯速度，并提前抵消向内惯性；脚本参考和原生实现保持同一规则。


## 应用与自动检查退出

正常退出统一使用 `RuntimeCleanup.cleanup_tree`：先取消预热、关闭池/音频创建入口，释放脱树爆炸实例和缓存，再把场景交给帧尾删除；等待音频播放对象弱引用失效，最多等待 2 秒，超时将成功码改为失败。窗口关闭由 SceneManager.request_quit 接入，保留原非零退出码。普通换场景不调用应用级 shutdown。

SceneTree 自动检查继承 `scripts/test/automated_check_tree.gd`，用 `finish_check(code)` 结束，并在结束前断开持续采样回调。strict native 故障仍立即退出 2，不改成优雅结束。静音仅由自动化启动器环境标记控制，用户编辑器/F6 的音频行为保留。

check.py 对正常用例要求具体成功标记、`runtime_cleanup: OK` 和无 ObjectDB/资源/RID 残留，兼容引擎的单数/复数诊断。故意遗留一个脱树 Node 的负对照即使退出 0 也必须判 FAIL。manifest 的 `clean_exit_required` 与 `exit_resource_diagnostics` 单独记录此门禁；strict 故障日志仍单列。

2026-10-03 的 Mac mini 验证已清除正常库的池、音频、CanvasItem/纹理诊断。ASan 宿主的 npc_pilot_check 与 space_showcase_check 仍报 6/4 个 DummyShader RID。缩小复现只在预加载 ASan 运行时的官方 headless 上出现，扩展关闭后综合场景对应的 4 个仍在；插桩整组状态保留 FAIL，不屏蔽诊断，也不在扩展中释放这些引擎 RID。当前树的 Win11 构建与显式 native 运行见仓库 `AGENTS/plan/cpp_review_remain_20261003.md`。iOS 运行和正式性能对照仍缺。
