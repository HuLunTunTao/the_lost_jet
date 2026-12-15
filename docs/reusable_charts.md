# Godot 4.7 可复用图表

把 `scene/ui/component/charts/` 和 `scripts/ui/component/charts/` 连同脚本 UID 复制到另一个项目的相同位置，等待编辑器完成导入。控件使用父级主题或 Godot 默认字体。界面文案为中文，目标项目需要可显示中文的字体。调整目录时请通过 Godot 文件系统面板移动资源。

图表不需要 RPG 会话、交易所、原生战斗库或 Autoload。金融页面位于 `scene/ui/component/finance/`，负责将本游戏数据转换为图表输入。

## K 线

将 `candlestick_chart.tscn` 拖入容器，在 Inspector 设置价格精度、可见周期数和颜色。日期位置采用连续整数序号。输入为按时间正序排列的字典数组，价格为有限整数或浮点数，最高、最低价须覆盖开收价。可选字段 `event` 为事件文字。

```gdscript
@onready var chart: CandlestickChart = $CandlestickChart

func _ready() -> void:
	chart.bar_selected.connect(_selected)
	chart.set_bars([
		{"open": 15, "high": 19, "low": 14, "close": 17},
		{"open": 17, "high": 18, "low": 16, "close": 16, "event": "港口停运"}
	], 101)

func _selected(index: int, bar: Dictionary) -> void:
	print(chart.first_number + index, "  ", bar.close)
```

| 方法或信号 | 语义 |
|---|---|
| `set_bars(rows, number, preserve)` | 批量替换。首根显示序号默认 1。滚动数据源传入新首序号及 `true`，保留历史窗口和选中序号。 |
| `await set_bars_async(rows, number, preserve, budget_usec)` | 在场景树内分帧构建索引，默认每帧约 2 毫秒。期间继续显示旧数据，调用方保持输入只读。 |
| `append_bar(row)`、`update_last(row)` | 追加新周期或更新最后一根。只重算受影响的区块。 |
| `cancel_load()` | 中止分帧加载。其他数据写入也会取消加载。取消或输入无效时加载返回 false，旧数据不被替换。 |
| `fit_all()`、`reset_view()` | 显示全部或回到最新周期。 |
| `pan_to(start, width)`、`zoom_at(factor, anchor)` | 以原始索引和根数调整窗口。锚点为 0 到 1 的横向比例，小于 1 的倍率放大。 |
| `bar_selected(index, bar)`、`view_changed(first, end)` | 从零开始的原始索引，区间右端不包含在内。 |

滚轮或触控板捏合围绕指针缩放，左键拖动平移。单击锁定原始周期，再次点击或右键解锁。双击空白或按 End 回到最新，Home 全览。图表获得焦点后方向键逐根移动，正负键缩放。

高密度时按 2 的幂聚合，开盘取首根，收盘取末根，最高最低覆盖整个桶。悬停读数对应整桶，点击选择指针下的原始周期。金点表示至少一个事件，事件按钮可逐条定位。光标层独立绘制。历史索引占用随原始根数线性增长，分帧替换会暂时同时持有两份索引。业务层自行管理历史留存。

## 股权关系

将 `ownership_chart.tscn` 拖入容器。控件只展示给定的一页，左右各最多 5 个节点，金额及股权计算由调用方负责。

```gdscript
@onready var graph: OwnershipChart = $OwnershipChart

func _ready() -> void:
	graph.selected.connect(func(id: StringName) -> void: print(id))
	graph.set_relations(&"port", {"fund": 0.55}, {"fleet": 0.7},
		{"port": "港务公司", "fund": "运输基金", "fleet": "船队"})
```

可选参数 `blocked` 和 `cyclic` 用 ID 作键，分别控制禁止跳转和循环标识。`totals` 为完整的左右侧条目数，`caption` 为中心副标题。设置 `indirect` 可切换穿透股东标题。未披露数据由上游过滤。
