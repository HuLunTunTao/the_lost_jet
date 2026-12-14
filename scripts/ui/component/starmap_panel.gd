class_name StarmapPanel
extends Control

## 3 重力井星图与跃迁面板：全屏居中弹窗，节点按画布比例自适应排布，防止偏离或截断。

const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")
const WELL_BTN_SIZE: Vector2 = Vector2(204.0, 74.0)

signal jump_requested(target_well_id: StringName)
signal closed

var _state: UniverseState
var _can_jump: bool = false
var _embedded: bool = false
var _selected_well_id: StringName = &""
var _frame: PanelContainer
var _detail_label: Label
var _jump_btn: Button
var _map_canvas: _StarmapCanvas
var _well_buttons: Dictionary = {}


func setup(state: UniverseState, can_jump: bool, embedded: bool = false) -> void:
	_state = state
	_can_jump = can_jump
	_embedded = embedded
	_selected_well_id = state.current_well_id


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var host: Control
	if _embedded:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		host = self
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var bg := ColorRect.new()
		bg.color = Color(0.01, 0.02, 0.05, 0.78)
		add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var center := CenterContainer.new()
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		_frame = PanelContainer.new()
		_frame.name = "StarmapFrame"
		_frame.custom_minimum_size = Vector2(1180.0, 680.0)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.03, 0.06, 0.13, 0.96)
		style.border_color = Color(0.32, 0.82, 1.0, 0.92)
		style.set_border_width_all(2)
		style.set_corner_radius_all(10)
		style.set_content_margin_all(24)
		_frame.add_theme_stylebox_override("panel", style)
		center.add_child(_frame)
		host = _frame

	var root_box := VBoxContainer.new()
	root_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_theme_constant_override("separation", 14)
	host.add_child(root_box)
	if _embedded:
		root_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root_box.add_child(header)

	var title := Label.new()
	title.text = "星域跃迁星图 · 3 重力井航道"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", UI_FONT)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.45, 0.92, 1.0, 1.0))
	header.add_child(title)

	var mode_tag := Label.new()
	mode_tag.text = "[星门跃迁链路就绪]" if _can_jump else "[预览模式 · 靠拢星门即可跃迁]"
	mode_tag.add_theme_font_override("font", UI_FONT)
	mode_tag.add_theme_font_size_override("font_size", 19)
	mode_tag.add_theme_color_override("font_color", Color(0.45, 0.98, 0.72, 1.0) if _can_jump else Color(1.0, 0.8, 0.36, 1.0))
	header.add_child(mode_tag)

	if not _embedded:
		var close_btn := Button.new()
		close_btn.text = "关闭 %s" % InputPrompt.bracket(&"cancel")
		close_btn.custom_minimum_size = Vector2(150.0, 42.0)
		close_btn.add_theme_font_override("font", UI_FONT)
		close_btn.add_theme_font_size_override("font_size", 18)
		close_btn.pressed.connect(func() -> void: closed.emit())
		header.add_child(close_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root_box.add_child(body)

	var map_panel := PanelContainer.new()
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_panel.custom_minimum_size = Vector2(620.0, 460.0)
	map_panel.clip_contents = true
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.015, 0.03, 0.075, 1.0)
	mstyle.border_color = Color(0.24, 0.52, 0.78, 0.8)
	mstyle.set_border_width_all(2)
	mstyle.set_corner_radius_all(8)
	map_panel.add_theme_stylebox_override("panel", mstyle)
	body.add_child(map_panel)

	_map_canvas = _StarmapCanvas.new(self)
	_map_canvas.name = "MapCanvas"
	_map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_canvas.resized.connect(_layout_well_buttons)
	map_panel.add_child(_map_canvas)

	for wid in _state.wells:
		var def := _state.wells[wid] as GravityWellDef
		var btn := Button.new()
		btn.name = "WellBtn_%s" % String(wid)
		btn.text = def.display_name + ("\n(当前位置)" if wid == _state.current_well_id else "\n(点击选中)")
		btn.custom_minimum_size = WELL_BTN_SIZE
		btn.size = WELL_BTN_SIZE
		btn.add_theme_font_override("font", UI_FONT)
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(_select_well.bind(wid))
		_map_canvas.add_child(btn)
		_well_buttons[wid] = btn

	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(360.0, 0.0)
	side.add_theme_constant_override("separation", 16)
	body.add_child(side)

	var detail_card := PanelContainer.new()
	detail_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dstyle := StyleBoxFlat.new()
	dstyle.bg_color = Color(0.05, 0.09, 0.17, 0.92)
	dstyle.border_color = Color(0.24, 0.48, 0.72, 0.7)
	dstyle.set_border_width_all(1)
	dstyle.set_corner_radius_all(8)
	dstyle.set_content_margin_all(16)
	detail_card.add_theme_stylebox_override("panel", dstyle)
	side.add_child(detail_card)

	_detail_label = Label.new()
	_detail_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.add_theme_font_override("font", UI_FONT)
	_detail_label.add_theme_font_size_override("font_size", 19)
	_detail_label.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0, 1.0))
	detail_card.add_child(_detail_label)

	_jump_btn = Button.new()
	_jump_btn.custom_minimum_size = Vector2(0.0, 62.0)
	_jump_btn.add_theme_font_override("font", UI_FONT)
	_jump_btn.add_theme_font_size_override("font_size", 22)
	_jump_btn.pressed.connect(_on_jump_pressed)
	side.add_child(_jump_btn)

	_refresh_selection()
	_layout_well_buttons.call_deferred()


func get_frame_rect() -> Rect2:
	if is_instance_valid(_frame):
		return _frame.get_global_rect()
	return get_global_rect()


func get_map_canvas() -> Control:
	return _map_canvas


func well_screen_center(well_id: StringName) -> Vector2:
	var canvas_size := _map_canvas.size if is_instance_valid(_map_canvas) and _map_canvas.size.x > 10.0 else Vector2(740.0, 520.0)
	# 按画布比例排布三个重力井节点，保证四周留白充裕、绝不溢出右栏。
	match well_id:
		&"qiming_hub":
			return Vector2(canvas_size.x * 0.25, canvas_size.y * 0.50)
		&"red_iron_belt":
			return Vector2(canvas_size.x * 0.73, canvas_size.y * 0.27)
		&"shattered_rim":
			return Vector2(canvas_size.x * 0.73, canvas_size.y * 0.74)
		_:
			var def := _state.wells.get(well_id) as GravityWellDef
			return def.map_position if def != null else canvas_size * 0.5


func _layout_well_buttons() -> void:
	if not is_instance_valid(_map_canvas):
		return
	for wid in _well_buttons:
		var btn := _well_buttons[wid] as Button
		if btn == null:
			continue
		var center := well_screen_center(wid)
		btn.position = center - WELL_BTN_SIZE * 0.5
		btn.size = WELL_BTN_SIZE
	_map_canvas.queue_redraw()


func _select_well(well_id: StringName) -> void:
	_selected_well_id = well_id
	_refresh_selection()
	if _map_canvas != null:
		_map_canvas.queue_redraw()


func _refresh_selection() -> void:
	var target := _state.wells.get(_selected_well_id) as GravityWellDef
	var current := _state.current_well()
	if target == null or current == null:
		return
	var danger_labels: Array[String] = ["安全（巡逻覆盖）", "中危（零星海盗）", "高危（海盗盘踞）"]
	var danger_text: String = danger_labels[clampi(target.danger_level, 0, 2)]
	var station_mode := "可步行 2D 空间站" if target.has_walkable_interior else "港口接驳终端"
	_detail_label.text = "【%s】\n%s\n\n主站点：%s\n站点形态：%s\n危险等级：%s\n\n%s" % [
		target.display_name,
		target.subtitle,
		target.station_name,
		station_mode,
		danger_text,
		target.port_greeting,
	]
	if target.well_id == current.well_id:
		_jump_btn.disabled = true
		_jump_btn.text = "当前已在该重力井"
	elif not current.connected_wells.has(target.well_id):
		_jump_btn.disabled = true
		_jump_btn.text = "无直连跃迁航道"
	elif not _can_jump:
		_jump_btn.disabled = true
		_jump_btn.text = "请飞至跃迁门旁启动跃迁"
	else:
		_jump_btn.disabled = false
		_jump_btn.text = "启动跃迁 -> 「%s」" % target.display_name


func _on_jump_pressed() -> void:
	if _jump_btn.disabled:
		return
	jump_requested.emit(_selected_well_id)


class _StarmapCanvas:
	extends Control

	var _owner_panel: StarmapPanel

	func _init(owner_panel: StarmapPanel) -> void:
		_owner_panel = owner_panel

	func _draw() -> void:
		if _owner_panel == null or _owner_panel._state == null:
			return
		var grid_color := Color(0.22, 0.42, 0.68, 0.14)
		for x in range(0, int(size.x) + 1, 60):
			draw_line(Vector2(float(x), 0.0), Vector2(float(x), size.y), grid_color, 1.0)
		for y in range(0, int(size.y) + 1, 60):
			draw_line(Vector2(0.0, float(y)), Vector2(size.x, float(y)), grid_color, 1.0)

		var drawn := {}
		var wells := _owner_panel._state.wells
		for wid in wells:
			var a := wells[wid] as GravityWellDef
			var pos_a := _owner_panel.well_screen_center(wid)
			for nid in a.connected_wells:
				if not wells.has(nid):
					continue
				var key := "%s->%s" % [String(wid), String(nid)] if String(wid) < String(nid) else "%s->%s" % [String(nid), String(wid)]
				if drawn.has(key):
					continue
				drawn[key] = true
				var pos_b := _owner_panel.well_screen_center(nid)
				draw_line(pos_a, pos_b, Color(0.35, 0.78, 1.0, 0.6), 3.0, true)

		var current_pos := _owner_panel.well_screen_center(_owner_panel._state.current_well_id)
		draw_arc(current_pos, 118.0, 0.0, TAU, 48, Color(0.32, 0.92, 1.0, 0.6), 2.5, true)
		var selected_pos := _owner_panel.well_screen_center(_owner_panel._selected_well_id)
		draw_arc(selected_pos, 128.0, 0.0, TAU, 48, Color(1.0, 0.82, 0.28, 0.92), 3.5, true)
