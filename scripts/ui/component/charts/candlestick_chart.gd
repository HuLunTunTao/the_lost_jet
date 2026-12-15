class_name CandlestickChart
extends VBoxContainer

## 序号均为原始数据索引，end 不含末端。序号显示时再加 first_number。
signal bar_selected(index: int, bar: Dictionary)
signal view_changed(first: int, end: int)

## 默认窗口容纳的周期数。
@export_range(8, 512) var default_span: int = 60
## 价格小数位。
@export_range(0, 6) var decimals: int = 2
## 上涨和持平的颜色。
@export var rising := Color("#91d2b2")
## 下跌的颜色。
@export var falling := Color("#ff806a")
## 行情事件和十字线的颜色。
@export var accent := Color("#efbb69")

const GRID := Color("#25424a")
const MUTED := Color("#aac3c6")
const MIN_SPAN := 8.0
var series := CandleSeries.new()
var first_number := 1
var left := 0.0
var span := 60.0
var selected := -1
var drawn_bars := 0
var _follow := true
var _fit := false
var _default_window := true
var _load_generation := 0
var _pointer := Vector2.INF
var _press := Vector2.INF
var _drag_left := 0.0
var _dragged := false
var _area := Rect2()
var _high := 1.0
var _low := 0.0
var _step := 1
var _hint: String
var _last_range := Vector2i(-1, -1)
@onready var plot: Control = $Plot
@onready var cursor: Control = $Plot/Cursor
@onready var readout: Label = $Readout

func _ready() -> void:
	_hint = $Hint.text
	plot.draw.connect(_draw_plot)
	cursor.draw.connect(_draw_cursor)
	plot.gui_input.connect(_input_plot)
	plot.mouse_exited.connect(_leave)
	plot.resized.connect(plot.queue_redraw)
	$Toolbar/ZoomIn.pressed.connect(zoom_at.bind(0.7, 0.5))
	$Toolbar/ZoomOut.pressed.connect(zoom_at.bind(1.0 / 0.7, 0.5))
	$Toolbar/Fit.pressed.connect(fit_all)
	$Toolbar/Latest.pressed.connect(reset_view)
	$Toolbar/Previous.pressed.connect(jump_event.bind(-1))
	$Toolbar/Next.pressed.connect(jump_event.bind(1))
	_update()

## 暂存并校验整批数据，失败时保留旧视图。数据按时间升序。
func set_bars(bars: Array, number: int = 1, preserve: bool = false) -> bool:
	cancel_load()
	var next := CandleSeries.new()
	for item in bars:
		if not item is Dictionary or not next.append(item):
			return false
	_install(next, number, preserve)
	return true

## 大批历史分帧建立索引，加载期间可继续操作旧行情。调用者在完成前保持输入只读。
func set_bars_async(bars: Array, number: int = 1, preserve: bool = false, budget_usec: int = 2000) -> bool:
	if not is_inside_tree():
		return false
	cancel_load()
	var generation := _load_generation
	var next := CandleSeries.new()
	var start := Time.get_ticks_usec()
	var budget := clampi(budget_usec, 250, 8000)
	for item in bars:
		if not item is Dictionary or not next.append(item):
			return false
		if Time.get_ticks_usec() - start >= budget:
			await get_tree().process_frame
			if generation != _load_generation or not is_inside_tree() or is_queued_for_deletion():
				return false
			start = Time.get_ticks_usec()
	_install(next, number, preserve)
	return true

func cancel_load() -> void:
	_load_generation += 1

func _exit_tree() -> void:
	cancel_load()

func _install(next: CandleSeries, number: int, preserve: bool) -> void:
	var shift := first_number - number
	_last_range = Vector2i(-1, -1)
	first_number = number
	series = next
	if not preserve:
		reset_view()
	else:
		if selected >= 0:
			selected += shift
			if selected < 0 or selected >= series.size():
				selected = -1
		left += shift
		_update()

func append_bar(bar: Dictionary) -> bool:
	cancel_load()
	if not series.append(bar):
		return false
	_update()
	return true

func update_last(bar: Dictionary) -> bool:
	cancel_load()
	if not series.replace_last(bar):
		return false
	_update()
	return true

func reset_view() -> void:
	selected = -1
	_fit = false
	_follow = true
	_default_window = true
	_update()

func fit_all() -> void:
	_default_window = false
	_fit = true
	_follow = true
	_update()

func zoom_at(factor: float, anchor: float) -> void:
	if not is_finite(factor) or factor <= 0 or not is_finite(anchor):
		return
	var next := clampf(span * factor, MIN_SPAN, maxf(MIN_SPAN, series.size()))
	pan_to(left + (span - next) * clampf(anchor, 0, 1), next)

func pan_to(start: float, width: float) -> void:
	if not is_finite(start) or not is_finite(width):
		return
	_fit = false
	_default_window = false
	span = clampf(width, MIN_SPAN, maxf(MIN_SPAN, series.size()))
	left = clampf(start, 0, maxf(0, series.size() - span))
	_follow = left + span >= series.size() - 0.0001
	_update()

func _update() -> void:
	if _fit:
		span = maxf(MIN_SPAN, series.size())
	elif _default_window:
		span = clampf(series.size(), MIN_SPAN, default_span)
	if _follow:
		left = maxf(0, series.size() - span)
	else:
		left = clampf(left, 0, maxf(0, series.size() - span))
	if is_node_ready():
		# Godot 合并同帧的 queue_redraw，输入回调中不扫描行情。
		plot.queue_redraw()
		cursor.queue_redraw()

func jump_event(direction: int) -> void:
	var index := selected
	if direction < 0:
		index = series.previous_event(index if index >= 0 else ceili(left + span))
	else:
		index = series.next_event(index if index >= 0 else floori(left) - 1)
	if index >= 0:
		_select(index)
		var width := minf(span, default_span)
		pan_to(index + 0.5 - width / 2.0, width)

func _select(index: int) -> void:
	selected = index
	if index >= 0:
		bar_selected.emit(index, series.aggregate(index, index + 1))
	cursor.queue_redraw()

func _leave() -> void:
	_pointer = Vector2.INF
	cursor.queue_redraw()

func _index_at(x: float) -> int:
	return floori(left + (x - _area.position.x) * span / maxf(_area.size.x, 1))

func _input_plot(event: InputEvent) -> void:
	if series.size() == 0 or _area.size.x <= 0:
		return
	if event is InputEventMouseMotion:
		_pointer = event.position
		if _press.is_finite() and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_dragged = _dragged or _press.distance_to(event.position) > 4
			if _dragged:
				pan_to(_drag_left + (_press.x - event.position.x) * span / _area.size.x, span)
		cursor.queue_redraw()
	elif event is InputEventMouseButton:
		_pointer = event.position
		var anchor: float = (event.position.x - _area.position.x) / _area.size.x
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				var delta := clampf(event.factor if event.factor > 0 else 1.0, 0.01, 8.0)
				zoom_at(pow(1.22, -delta if event.button_index == MOUSE_BUTTON_WHEEL_UP else delta), anchor)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				plot.grab_focus()
				_press = event.position
				_drag_left = left
				_dragged = event.double_click
				if event.double_click:
					_press = Vector2.INF
					reset_view()
			else:
				var index := _index_at(event.position.x)
				if _press.is_finite() and not _dragged and index >= 0 and index < series.size():
					_select(index if index != selected else -1)
				_press = Vector2.INF
				_dragged = false
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_select(-1)
		else:
			return
	elif event is InputEventMagnifyGesture:
		zoom_at(1.0 / maxf(0.01, event.factor), (event.position.x - _area.position.x) / _area.size.x)
	elif event is InputEventPanGesture:
		pan_to(left + event.delta.x * span * 0.025, span)
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT, KEY_RIGHT:
				var start := selected if selected >= 0 else mini(series.size()-1, ceili(left+span)-1)
				_select(clampi(start + (-1 if event.keycode == KEY_LEFT else 1), 0, series.size()-1))
				if selected < left or selected + 1 > left + span:
					pan_to(selected + 0.5 - span * 0.5, span)
			KEY_HOME: fit_all()
			KEY_END: reset_view()
			KEY_EQUAL, KEY_PLUS: zoom_at(0.8, 0.5)
			KEY_MINUS: zoom_at(1.25, 0.5)
			_: return
	else:
		return
	plot.accept_event()

func _x(index: float) -> float:
	return _area.position.x + (index - left) * _area.size.x / span

func _y(value: float) -> float:
	return _area.position.y + (_high - value) * _area.size.y / (_high - _low)

func _price(value: float) -> String:
	return "%.*f" % [decimals, value]

func _draw_plot() -> void:
	drawn_bars = 0
	plot.draw_rect(Rect2(Vector2.ZERO, plot.size), Color("#08181e"))
	var begin := floori(left)
	var end := mini(series.size(), ceili(left + span))
	if begin >= end:
		_area = Rect2()
		$Toolbar/Range.text = "暂无行情"
		cursor.queue_redraw()
		return
	var range_bar := series.aggregate(begin, end)
	var margin := maxf((range_bar.high - range_bar.low) * 0.1, maxf(absf(range_bar.high)*0.001, pow(10,-decimals)))
	_high = range_bar.high + margin
	_low = range_bar.low - margin
	var font := get_theme_default_font()
	var axis := 64.0
	for endpoint in [_low, _high]:
		axis = maxf(axis, font.get_string_size(_price(endpoint), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 16)
	_area = Rect2(axis, 17, maxf(1, plot.size.x - axis - 16), maxf(1, plot.size.y - 45))
	for i in 5:
		var y := _area.position.y + _area.size.y*i/4.0
		plot.draw_line(Vector2(axis,y), Vector2(_area.end.x,y), GRID)
		plot.draw_string(font, Vector2(0,y+5), _price(lerpf(_high,_low,i/4.0)), HORIZONTAL_ALIGNMENT_RIGHT, axis-9, 15, MUTED)
	var pixels := _area.size.x / span
	_step = 1
	while pixels * _step < 4.0:
		_step <<= 1
	# 按绝对区块对齐，平移时仅裁切首尾两个桶。
	var first := begin
	while first < end:
		var stop := mini(end, first - first % _step + _step)
		var bar := series.aggregate(first, stop)
		var x := clampf(_x((first + stop) * 0.5), axis, _area.end.x)
		var width := clampf((stop-first)*pixels*0.72, 1.0, 24.0)
		var color := rising if bar.close >= bar.open else falling
		var top := _y(bar.high)
		plot.draw_line(Vector2(x,top), Vector2(x,_y(bar.low)), color, 1.2)
		plot.draw_rect(Rect2(x-width/2, _y(maxf(bar.open, bar.close)), width, maxf(1.6, absf(_y(bar.close)-_y(bar.open)))), color)
		if bar.event_count:
			plot.draw_circle(Vector2(x,top-8), 3.5, accent)
		first = stop
		drawn_bars += 1
	var ticks := mini(5, end - begin)
	for i in ticks:
		var index := begin + roundi((end - begin - 1)*float(i)/maxi(1,ticks-1))
		plot.draw_string(font, Vector2(clampf(_x(index+0.5)-42, axis, plot.size.x-84),plot.size.y-6),
			str(first_number + index), HORIZONTAL_ALIGNMENT_CENTER, 84, 14, MUTED)
	$Toolbar/Range.text = "%d–%d  ·  %d 根/柱" % [first_number+begin, first_number+end-1, _step]
	if _last_range != Vector2i(begin, end):
		_last_range = Vector2i(begin, end)
		view_changed.emit(begin, end)
	cursor.queue_redraw()

func _draw_cursor() -> void:
	$Toolbar/Previous.disabled = series.previous_event(selected if selected >= 0 else ceili(left + span)) < 0
	$Toolbar/Next.disabled = series.next_event(selected if selected >= 0 else floori(left) - 1) < 0
	$Toolbar/ZoomIn.disabled = span <= MIN_SPAN
	$Toolbar/ZoomOut.disabled = span >= series.size()
	var index := selected
	var hovering := _area.has_point(_pointer) and not _dragged
	if index < 0:
		index = _index_at(_pointer.x) if hovering else mini(series.size()-1, ceili(left+span)-1)
	if index < 0 or index >= series.size():
		readout.text = "暂无行情" if not series.size() else ""
		$Hint.text = _hint
		return
	# 悬停显示聚合柱的真实开高低收，点击后锁定光标所在的原始周期。
	var begin := index
	var end := index + 1
	if hovering and selected < 0 and _step > 1:
		begin = maxi(floori(left), index - index % _step)
		end = mini(mini(series.size(), ceili(left + span)), index - index % _step + _step)
	var bar := series.aggregate(begin, end)
	var change: float = (bar.close - bar.open) * 100.0 / absf(bar.open) if bar.open != 0 else 0.0
	var label := str(first_number + begin)
	if end - begin > 1:
		label += "–" + str(first_number + end - 1)
	readout.text = "%s#%s   开 %s   高 %s   低 %s   收 %s   %+.2f%%" % [
		"锁定 " if selected >= 0 else "", label, _price(bar.open), _price(bar.high),
		_price(bar.low), _price(bar.close), change]
	readout.add_theme_color_override("font_color", rising if bar.close >= bar.open else falling)
	$Hint.text = "● " + str(bar.event) if bar.event_count else _hint
	if bar.event_count > 1:
		$Hint.text = "● 共 %d 条事件 · 最近一条  %s" % [bar.event_count, bar.event]
	$Hint.tooltip_text = str(bar.event)
	if (selected < 0 and not hovering) or index < floori(left) or index >= left + span:
		return
	var x := _x((begin+end)*0.5)
	var y := _y(bar.close) if selected >= 0 else _pointer.y
	cursor.draw_dashed_line(Vector2(x,_area.position.y), Vector2(x,_area.end.y), accent, 1, 5)
	cursor.draw_dashed_line(Vector2(_area.position.x,y), Vector2(_area.end.x,y), accent, 1, 5)
	cursor.draw_circle(Vector2(x,_y(bar.close)), 4, accent)
	var value := _high - (y - _area.position.y) * (_high - _low) / _area.size.y
	cursor.draw_rect(Rect2(0,y-11,_area.position.x,22), accent)
	cursor.draw_string(get_theme_default_font(), Vector2(0,y+5), _price(value), HORIZONTAL_ALIGNMENT_CENTER, _area.position.x, 15, Color("#071820"))
