class_name SpaceNetChart
extends Control

const INK := Color("#ffe9bb")
const MINT := Color("#92cbb0")
const RED := Color("#ff806a")
const GOLD := Color("#efbb69")
const GRID := Color("#25424a")
var state: UniverseState
var company: StringName
var graph := false
var zoom := 1.0
var pan := Vector2.ZERO
var events: Dictionary = {}

signal selected(id: StringName)
const PER_SIDE := 5
var upstream: Dictionary = {}
var downstream: Dictionary = {}
var loops: Dictionary = {}
var indirect := false
var side_totals := Vector2i.ZERO
var hits: Array[Dictionary] = []
var _pressed := Vector2.INF
var _dragged := false

func reset_view() -> void:
	zoom = 1
	pan = Vector2.ZERO
	queue_redraw()

func entity_at(point: Vector2) -> StringName:
	var local := (point - size * 0.5 - pan) / zoom
	for hit in hits:
		if hit.rect.has_point(local):
			return hit.id
	return &""


func _ready() -> void:
	clip_contents = true
	custom_minimum_size.y = 410 if graph else 245

func _gui_input(event: InputEvent) -> void:
	if not graph:
		if event is InputEventMouseMotion:
			tooltip_text = ""
			for x in events:
				if absf(event.position.x - float(x)) < 8:
					tooltip_text = events[x]
		return
	if event is InputEventMouseMotion:
		var id := entity_at(event.position)
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if state.equity.visible(id) else CURSOR_ARROW
		tooltip_text = state.equity.title(id) if id != &"" else ""
		if not _pressed.is_finite() or not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			return
		_dragged = _dragged or event.position.distance_to(_pressed) > 5
		if _dragged:
			pan += event.relative
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pressed = event.position
				_dragged = false
				if event.double_click and entity_at(event.position) == &"":
					reset_view()
			else:
				var id := entity_at(event.position)
				if not _dragged and _pressed.is_finite() and id == entity_at(_pressed) and state.equity.visible(id):
					selected.emit(id)
				_pressed = Vector2.INF
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor := 1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12
			var old := zoom
			zoom = clampf(zoom * factor, 0.55, 2.5)
			pan += (event.position - size * 0.5 - pan) * (1.0 - zoom / old)
		else:
			return
	else:
		return
	accept_event()
	queue_redraw()

func _text(point: Vector2, value: String, ink: Color, width: float = 152) -> void:
	draw_string(get_theme_default_font(), point - Vector2(width / 2, -6), value, HORIZONTAL_ALIGNMENT_CENTER, width, 17, ink)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#08181e"))
	if graph:
		_draw_graph()
	else:
		_draw_bars()

func _draw_bars() -> void:
	events.clear()
	var bars: Array = state.exchange.history[company].duplicate()
	bars.append(state.exchange.current[company])
	var high := 0
	var low := 10001
	for bar in bars:
		high = maxi(high, bar.high)
		low = mini(low, bar.low)
	high += 2
	low -= 2
	var h := size.y - 44.0
	var step := (size.x - 76.0) / maxi(24, bars.size())
	var scale_y := h / (high - low)
	for i in 5:
		var y := 22.0 + h * i / 4
		draw_line(Vector2(58, y), Vector2(size.x, y), GRID)
		_text(Vector2(28, y), "%.1f" % (high - h * i / 4 / scale_y), MINT, 56)
	for i in bars.size():
		var bar: Dictionary = bars[i]
		var x := 62.0 + step * (i + 0.5)
		var color := MINT if bar.close >= bar.open else RED
		var top := 22.0 + (high - int(bar.high)) * scale_y
		var bottom := 22.0 + (high - int(bar.low)) * scale_y
		var body := 22.0 + (high - maxi(bar.open, bar.close)) * scale_y
		draw_line(Vector2(x, top), Vector2(x, bottom), color, 1.5)
		var width := minf(16, step * 0.7)
		draw_rect(Rect2(x - width / 2, body, width, maxf(2.0, absf(bar.open - bar.close) * scale_y)), color)
		if bar.event != "":
			draw_circle(Vector2(x, top - 10), 4, GOLD)
			events[x] = bar.event

# 仅绘制当前页的两列关系；坐标始终以焦点实体为原点。
func _draw_graph() -> void:
	hits.clear()
	draw_set_transform(size * 0.5 + pan, 0.0, Vector2.ONE * zoom)
	_draw_side(upstream, -1, "穿透股东" if indirect else "直接股东")
	_draw_side(downstream, 1, "对外投资")
	var box := Rect2(-126, -38, 252, 76)
	draw_rect(box, Color("#25302c"))
	draw_rect(box, GOLD, false, 2)
	_text(Vector2(0, -12), state.equity.title(company), GOLD, 240)
	_text(Vector2(0, 14), StockExchange.SYMBOL.get(company, "当前主体"), MINT)

func _draw_side(rows: Dictionary, side: int, heading: String) -> void:
	var x := side * minf(530, size.x * 0.5 - 154)
	var total := side_totals.x if side < 0 else side_totals.y
	_text(Vector2(x, -177), "%s  ·  %d" % [heading, total], MINT, 260)
	var count := rows.size()
	if count <= 0:
		_text(Vector2(x, 0), "本页无记录", MINT)
		return
	var i := 0
	for id in rows:
		var y := (i - (count - 1) * 0.5) * 66 + 15
		i += 1
		var pos := Vector2(x, y)
		var rect := Rect2(pos - Vector2(143,26), Vector2(286,52))
		hits.append({"id":id, "rect":rect})
		var link_color := RED if loops.has(id) else MINT
		var outer := Vector2(x - side * 143, y)
		var inner := Vector2(side * 126, y * 0.18)
		var tip := inner if side < 0 else outer
		var tail := outer if side < 0 else inner
		var dir := (tip - tail).normalized()
		draw_line(tail, tip, link_color, 1.7, true)
		for angle: float in [-0.48, 0.48]:
			draw_line(tip, tip - dir.rotated(angle) * 12, link_color, 2)
		draw_rect(rect, Color("#122d35"))
		draw_rect(rect, RED if loops.has(id) else GRID, false, 2)
		_text(pos - Vector2(0,10), state.equity.title(id), INK, 270)
		var hint := "  ·  环内" if loops.has(id) else ""
		_text(pos + Vector2(0,11), "%.2f%%%s" % [rows[id]*100, hint], link_color, 250)
