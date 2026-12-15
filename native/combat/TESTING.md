# 三平台构建与测试

本文维护可复用流程，不保存设备地址、用户路径、账号或单次成绩。命令从项目根执行；`python` 指选定环境的解释器，`<godot>` 指实际 Godot 可执行文件，`<label>` 是本地记录标签。需要 Godot **4.8**、Python **3.9+**、Git、SCons **4+**；静态检查工具固定 clang-format/clang-tidy **22.1.7**。依赖/API 以 dependency.json 为准。

## 工具链与产物

| 宿主 | 编译器 | 构建参数 | 加载产物 |
|---|---|---|---|
| macOS | Apple Clang，Xcode Command Line Tools | platform=macos arch=arm64 或 x86_64 | libcombat.macos.template_debug/release.<arch>.dylib |
| Windows | Visual Studio C++ 桌面工具、Windows SDK；开发者终端中的 MSVC | platform=windows arch=x86_64 | combat.windows.template_debug/release.x86_64.dll |
| Linux | GCC/G++ 或 Clang，C++17 工具链 | platform=linux arch=x86_64 | libcombat.linux.template_debug/release.x86_64.so |

不同系统/架构的库不能互换。Godot 需要图形、窗口与音频运行库；Linux 前台验收需要已登录且未锁屏的图形会话，headless 不替代 GL 验收。下载官方引擎时核对版本、架构及官方校验和，不将安装包或系统运行库提交到仓库。

需要离线部署时，通过安全通道传送已锁定的绑定源码（含 Git 的 shallow/对象元数据）和隔离 SCons 纯 Python 模块，随后由 bootstrap 核对 commit；不关闭 TLS 校验。复制绑定缓存必须匹配 build_profile.json、平台、架构和工具链；否则仅复用源码，清理独立副本内的生成/对象缓存后重建。

选定 Python 环境安装 SCons：`python -m pip install "SCons>=4,<5"`；若不希望修改环境，可用 pip --target 安装到外部工具目录，并向构建器传 `--scons-path <目录>`。不依赖全局 SCons 恰好属于当前解释器。

## 共用入口

platform_workflow.py 复用 bootstrap.py、build.py、check.py，按 bootstrap → build → import → core → godot → window 顺序执行，失败停止；不管理 SSH、不安装系统依赖、不交换加载库、不发布。默认只构建 debug；`--dry-run` 仅输出计划，不执行、不写文件。

```sh
python native/combat/platform_workflow.py --stages bootstrap build import core godot --godot <godot> --device-label <label>
python native/combat/platform_workflow.py --stages build --target template_release
python native/combat/platform_workflow.py --stages core --core-sanitizers --device-label <label>
python native/combat/platform_workflow.py --stages window --godot <godot> --device-label <label>
```

Windows 在 VS Developer PowerShell/命令提示符执行相同 Python 入口，含空格的路径用引号。macOS Intel 可显式 --arch x86_64；Linux/Windows 当前加载清单只支持 x86_64。--compiler 可指定核心测试编译器；扩展构建工具链由 SCons/当前开发者环境决定。

入口接受 Godot 4.8 系列（包括 4.8.stable 和 4.8.x 补丁版本），并在导入日志出现 SCRIPT ERROR/ERROR 时拒绝继续。自动运行只静音 Master（AUTOMATED_TEST_MUTE_AUDIO=1），保留真实驱动；不改系统音量，用户编辑器/F6 不受影响。四个已迁移后端显式 native，不依赖 auto。新增实验后端应另行明确开关及覆盖范围，不能随环境变量意外扩大测试结论。

底层入口仍可独立使用：

```sh
python native/combat/bootstrap.py
python native/combat/build.py --label debug platform=linux arch=x86_64 target=template_debug compiledb=yes
python native/combat/check.py --checks static
python native/combat/check.py --checks core godot --device-label <label> --godot <godot>
```

构建器为 build/ 创建 .gdignore，避免 Windows .obj 被 Godot 当作模型导入。新副本从空 .godot 缓存开始导入，可以发现依赖 UID 缓存才成功的预加载；脚本 preload 使用明确的 res:// 路径，场景资源保留 UID 和路径。不要把重复导入后的成功当作首次导入没有错误。

修改 platform/arch 即可构建其他宿主目标。iOS 的 SDK、静态归档链接、签名与真机验收是独立流程，不属于本文三种桌面宿主验收。

## 日志、加载与结果

build.py 保存完整命令、依赖 commit、退出码和墙钟耗时至 .godot/perf_runs/cpp_draw/builds/；区分初次、增量、绑定缓存状态，下载与导入耗时另记。platform_workflow.py 的 workflow.json 和阶段日志在 .godot/perf_runs/platform_workflow/；check.py 的子 manifest 保存源码/库 SHA、成功标记、预期故障退出及诊断。

workflow 的 COMPLETED 仅表示所选阶段完成，**不代表无告警或正式性能过线**。查看子 manifest 的 PASS/PASS_WITH_FINDINGS/FAIL/INCOMPLETE；工具缺失或检测器未运行不算通过。正常检查需要业务成功、runtime_cleanup: OK 和无退出资源/RID残留；故意失败分别核对预期退出码，不能统一要求 0。

官方编辑器运行项目通常选择 debug 加载项；仅生成 release 文件不证明它被加载。release 验收在独立副本中备份正常 debug、将本平台 release 放到 debug 加载名，记录来源与实际加载文件 SHA，结束恢复备份。通用入口禁止把 release 构建与引擎验收放在同一调用中，以免误测旧 debug；手动准备别名后可独立调用 check.py。不要覆盖用户开发目录或把库别名永久提交。

## Sanitizer 边界

- 独立核心：macOS/Linux 使用 ASan+UBSan；MSVC 的组合检测尚未配置，check.py 返回 INCOMPLETE。没有检测器错误只证明已执行的覆盖路径。
- macOS 扩展：构建 sanitizers=address,undefined；独立副本替换加载入口，导入与测试均预加载相应工具链 ASan runtime。check.py 用 --sanitizers --asan-runtime。检测标记需证明实际加载插桩库。
- Linux 扩展：本版本 SConstruct 尚未开放 Linux 插桩目标。官方非 ASan Godot 的 RTLD_DEEPBIND 又与预加载 ASan 冲突；核心通过不代表扩展通过。补齐需要显式支持的扩展构建及 ASan Godot 宿主，不应通过屏蔽诊断、拦截 dlopen 或删插件冒充完成。
- Windows 扩展和 sanitizer 窗口：尚未配置；普通回归、窗口验收与检测结论分开。

自有扩展受插桩不代表宿主/绑定全覆盖；detect_leaks=0 不能证明无泄漏。debug/sanitizer 不用于正式性能。

## 窗口与性能经验

check.py window 是行为检查。macOS 应经 LaunchServices 激活；Windows 必须在已登录用户的交互桌面运行，SSH 服务会话不等于用户桌面；Linux 必须确认实际 DISPLAY、XAUTHORITY 和会话状态。相关值由操作者在本地配置，不写入仓库。

正式成绩另需持续的 OS 前台窗口/PID 与最小化记录，以及游戏的焦点、绘制记录。普通 Windows/Linux check.py window **没有独立 OS 前台监控**；退出 0 或一次 has_focus 不足以认定正式成绩有效。启动时一次前置，采样中不要反复抢焦点。系统遮挡、供电、温度、后台负载和图形驱动均记录；不擅自停其他任务。

[正式性能协议](../../docs/performance/README.md)：标准 Showcase、150舰/6站/72炮塔及持续增援，GL Compatibility、2200×1200、probe=0、vsync=0、max-fps=0；真实 CoreAudio/WASAPI/PulseAudio，A/B Master 静音一致。单设备独立进程交错 A/B，固定其他后端、只切被测模块。3 次中位数才是正式成绩；短/中测用于快速筛查，长测观察后期帧时与规模变化。不同设备不计算迁移收益。

基准或单项脚本通过 deferred_check_runner.gd 在 autoload 就绪后加载；直接 -s 提前解析 Global 的失败数据作废。POSIX shell 示例：

```sh
AUTOMATED_TEST_MUTE_AUDIO=1 CPP_DRAW_TEST_SCRIPT=res://scripts/test/space_showcase_benchmark.gd <godot> --path . --rendering-method gl_compatibility --resolution 2200x1200 --vsync 0 --max-fps 0 -s res://scripts/test/deferred_check_runner.gd -- --case=baseline --span=medium --probe=0
```

Windows PowerShell 用 $env:KEY='value' 设置同名变量，再调用引擎。不要未经检查使用历史脚本里的硬编码引擎路径、Dummy 音频或不匹配当前协议的参数。保留失败尝试，说明作废原因，不以重试覆盖失败日志。

## 公开与私有信息

提交前检查 staged diff。代码和本文只保留通用工具、相对路径、环境变量名和占位符；个人设备名称、账号、IP/域名、用户绝对路径、任务 PID、SHA 交付证据及单次成绩放到操作者私有记录。项目维护者的私有记录在原工作目录未跟踪的 AGENTS/，不要复制到新的受跟踪目录。原始 .godot/ 日志可能含绝对路径，忽略不等于适合公开上传。
