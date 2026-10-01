# Combat GDExtension

首个内核是 `ProjectileDrawBuilder`：把弹体位置、速度、颜色批量转换成 MultiMesh 绘制数据。弹体模拟与伤害继续由现有 ProjectilePool 管理。

另有实验内核 `CombatCandidateQuery`：保存原空间桶顺序的数值 ID 索引，返回附近候选。仅通过专用验收与基准脚本启用；普通 Ground/CombatRoster 尚未切换。候选后的短段碰撞、伤害与回收仍执行原脚本。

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

窗口驱动当前面向 macOS，依赖 osascript 按游戏 PID 前置窗口。只在预热开始时前置，采样中不抢焦点；若 `window_run_valid=false` 则拒绝该次成绩。Windows 使用对应平台的窗口启动方式运行同样的测试脚本。

微测包含参数传递和结果回传，测试 0–16384 个绘制实例。独立场景 `scene/test/kinetic_draw_scale.tscn` 有两种诊断模式：`draw` 仅构建/提交，`full` 保留原弹体移动与宽阶段查询，但没有目标或命中；实际显示上限仍是 2048，不改变正式场景。此场景不能替代 Showcase 正式成绩。

`deferred_check_runner.gd` 在自动加载初始化后才加载 SceneTree 测试，避免旧 PlaneHud/JetPlane 提前解析 Global 的启动顺序问题。GL buffer readback 检查使用真实窗口，Dummy 渲染器的读回结果不能作为布局依据。

核心内存检查示例（输出放临时目录）：

```sh
clang++ -std=c++17 -Wall -Wextra -Wpedantic -fno-exceptions -fno-rtti -ffp-contract=off -fsanitize=address,undefined -g -I native/combat native/combat/core/projectile_draw.cpp native/combat/tests/projectile_draw_test.cpp -o /tmp/projectile_draw_test
/tmp/projectile_draw_test
```

格式工具锁定 clang-format 22.1.7，配置位于本目录。clang-tidy 使用生成的 `compile_commands.json`，只检查自有源码。

## 候选查询接口试点

```sh
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite checks
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite profile
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite interface
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite battle
mlpython3119 scripts/test/run_cpp_collision_experiments.py --suite battle --span medium
mlpython3119 scripts/test/summarize_cpp_collision.py
```

原始数据在 `.godot/perf_runs/cpp_collision_v2/`。窗口驱动目前仅面向 macOS。双方绘制后端固定 native，战场对照只改变候选查询。细分探针采用测试子类与原方法哈希守卫，避免给正式 Pool 加计时分支；细分探针本身有明显开销，不能据其 FPS 判断收益。

快照字段为唯一非零的 int64 ID 与交错的 int32 格子 x/y；当前协议固定格长 256、查询 cell radius ≤64，超出范围明确失败。只按 dy/dx/桶内顺序输出整桶，不额外按精确距离或阵营裁剪。C++ 不保存 Node，脚本每次解析候选时检查存活，变更后立即使快照失效。强制线性查询使用原脚本，正式 native 对照拒绝这种回退。

微测包括首次快照成本的单独记录、每批查询中的重分桶/快照重建、跨语言返回和对象解析。全量快照不适合每次查询前都变更成员/格子/队伍的负载；正式默认启用前需完善增量更新或明确的后端选择策略。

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
