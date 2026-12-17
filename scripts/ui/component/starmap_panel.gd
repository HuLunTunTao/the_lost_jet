class_name StarmapPanel
extends Control

## 3 重力井星图与跃迁面板：全屏居中弹窗，节点按画布比例自适应排布，防止偏离或截断。

const WELL_BTN_SIZE: Vector2 = Vector2(204.0, 86.0)
const MARK_SCENE := preload("res://scene/ui/component/tablet/app/starmap/well_mark.tscn")
const DASH_SCENE := preload("res://scene/ui/component/tablet/app/starmap/lane_dash.tscn")
const REACHABLE_TINT := Color(1, 1, 1, 1)
const UNREACHABLE_TINT := Color(0.38, 0.42, 0.45, 1)

signal jump_requested(target_well_id: StringName)
signal closed

var _state: UniverseState
var _can_jump: bool = false
var _selected_well_id: StringName = &""
var _jump_range := 1
var _reach: StarmapReach
var _reach_origin: StringName = &""
var jump_range: int:
	get:
		return _jump_range
var _detail_label: Label
var _jump_btn: Button
var _map_canvas: _StarmapCanvas
var _well_buttons: Dictionary = {}
var _side_motion: Tween


func setup(state: UniverseState, can_jump: bool, _embedded: bool = false, jump_range_hops: int = 1) -> void:
	_state = state
	_can_jump = can_jump
	_selected_well_id = state.current_well_id
	set_jump_range(jump_range_hops)


## 引擎跳数。1–5 为有限距离，StarmapReach.UNLIMITED 表示不限。其它值保持原设置。
func set_jump_range(hops: int) -> void:
	if not StarmapReach.is_valid_range(hops) or hops == _jump_range:
		return
	_jump_range = hops
	if _map_canvas != null:
		_refresh_selection()
		_map_canvas.rebuild()


func remeasure() -> void:
	_reach = null
	_reach_origin = &""
	_sync_reach()
	if _map_canvas != null:
		_refresh_selection()
		_map_canvas.rebuild()


func distance_to(well_id: StringName) -> int:
	_sync_reach()
	if _reach == null:
		return -1
	return _reach.distance_to(well_id)


func can_reach(well_id: StringName) -> bool:
	_sync_reach()
	return _reach != null and _reach.can_reach(well_id, _jump_range)


## 现在只放行 1 跳。多跳启航以后改这里，可达性仍由 jump_range 决定。
func can_depart_to(well_id: StringName) -> bool:
	return distance_to(well_id) == 1 and can_reach(well_id)


func route_to(well_id: StringName) -> Array[StringName]:
	_sync_reach()
	if _reach == null or not can_reach(well_id):
		return []
	return _reach.route_to(well_id)


func _sync_reach() -> void:
	if _state == null:
		return
	var origin := _state.current_well_id
	if _reach != null and _reach_origin == origin:
		return
	_reach_origin = origin
	_reach = StarmapReach.measure(_state.wells, origin)


func set_jump_available(value: bool) -> void:
	if value != _can_jump:
		_can_jump = value
		_refresh_selection()

func _ready() -> void:
	var map_panel := $Layout/Map
	_detail_label = $Layout/Side/Details
	_jump_btn = $Layout/Side/Jump
	_jump_btn.pressed.connect(_on_jump_pressed)
	_map_canvas = _StarmapCanvas.new(self)
	_map_canvas.name = "MapCanvas"
	_map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_canvas.resized.connect(_layout_well_buttons)
	map_panel.add_child(_map_canvas)
	_sync_reach()

	for wid in _state.wells:
		var def := _state.wells[wid] as GravityWellDef
		var btn := preload("res://scene/ui/component/tablet/app/action.tscn").instantiate() as Button
		btn.name = "WellBtn_%s" % String(wid)
		btn.text = def.display_name + ("\n(当前位置)" if wid == _state.current_well_id else "\n(点击选中)")
		btn.custom_minimum_size = WELL_BTN_SIZE
		btn.size = WELL_BTN_SIZE
		btn.pressed.connect(_select_well.bind(wid))
		_map_canvas.add_child(btn)
		_well_buttons[wid] = btn

		if _can_jump and can_depart_to(wid):
			btn.focus_entered.connect(_select_well.bind(wid))
			if _selected_well_id == _state.current_well_id:
				_selected_well_id = wid
	_refresh_selection()
	_layout_well_buttons.call_deferred()


func get_frame_rect() -> Rect2:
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
	_map_canvas.rebuild()


func _select_well(well_id: StringName) -> void:
	var changed := well_id != _selected_well_id
	_selected_well_id = well_id
	_refresh_selection()
	if _map_canvas != null:
		_map_canvas.refresh_motion()
	if changed:
		_animate_side()


func _animate_side() -> void:
	if _detail_label == null:
		return
	if _side_motion:
		_side_motion.kill()
	_detail_label.modulate.a = 0.25
	_side_motion = create_tween().set_ignore_time_scale(true)
	_side_motion.tween_property(_detail_label, "modulate:a", 1.0, 0.2)


func _refresh_selection() -> void:
	var target := _state.wells.get(_selected_well_id) as GravityWellDef
	var current := _state.current_well()
	if target == null or current == null:
		return
	for wid in _well_buttons:
		var button := _well_buttons[wid] as Button
		button.theme_type_variation = &"Active" if wid == _selected_well_id else &""
		button.modulate = REACHABLE_TINT if can_reach(wid) else UNREACHABLE_TINT
	var danger_labels: Array[String] = ["安全（巡逻覆盖）", "中危（零星海盗）", "高危（海盗盘踞）"]
	var danger_text: String = danger_labels[clampi(target.danger_level, 0, 2)]
	var station_mode := "可步行空间站" if target.has_walkable_interior else "港口接驳终端"
	var distance := distance_to(target.well_id)
	var reach_text := "当前所在" if distance == 0 else ("无航道" if distance < 0 else "%d 跳 · %s" % [distance, "可达" if can_reach(target.well_id) else "超出引擎"])
	_detail_label.text = "%s\n%s\n\n主站点：%s\n站点形态：%s\n危险等级：%s\n航程：%s\n\n%s" % [
		target.display_name,
		target.subtitle,
		target.station_name,
		station_mode,
		danger_text,
		reach_text,
		target.port_greeting,
	]
	if target.well_id == current.well_id:
		_jump_btn.disabled = true
		_jump_btn.text = "当前已在该重力井"
	elif distance < 0:
		_jump_btn.disabled = true
		_jump_btn.text = "无航道连接"
	elif not can_reach(target.well_id):
		_jump_btn.disabled = true
		_jump_btn.text = "超出跃迁距离 · %d 跳" % distance
	elif not can_depart_to(target.well_id):
		_jump_btn.disabled = true
		_jump_btn.text = "引擎可达 · %d 跳" % distance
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
	var _backdrop: _MapBackdrop
	var _here: Node2D
	var _selected: Node2D
	var _dash: Path2D
	var _players: Array[AnimationPlayer] = []

	func _init(owner_panel: StarmapPanel) -> void:
		_owner_panel = owner_panel

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_backdrop = _MapBackdrop.new(self)
		_backdrop.name = "Backdrop"
		add_child(_backdrop)
		_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_here = StarmapPanel.MARK_SCENE.instantiate()
		_here.name = "Here"
		_here.modulate = Color(0.62, 0.84, 0.74)
		add_child(_here)
		_selected = StarmapPanel.MARK_SCENE.instantiate()
		_selected.name = "Selected"
		_selected.modulate = Color(0.95, 0.68, 0.32)
		add_child(_selected)
		_dash = StarmapPanel.DASH_SCENE.instantiate()
		_dash.name = "Dash"
		var curve := Curve2D.new()
		curve.add_point(Vector2.ZERO)
		curve.add_point(Vector2.ONE)
		_dash.curve = curve
		_dash.hide()
		add_child(_dash)
		for node in [_here, _selected, _dash]:
			_players.append(node.get_node("AnimationPlayer"))
		_here.get_node("AnimationPlayer").play(&"spin")
		_selected.get_node("AnimationPlayer").play(&"counter")
		# 平板把时间缩到 0.2。场景动画按真实时间推进，无窗口测试不空转。
		set_process(DisplayServer.get_name() != "headless")

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		var scale := Engine.time_scale
		if scale <= 0.0:
			return
		var step := delta / scale
		for player in _players:
			player.advance(step)

	func rebuild() -> void:
		if _backdrop != null:
			_backdrop.rebuild()
		refresh_motion()

	func refresh_motion() -> void:
		var panel := _owner_panel
		if panel == null or _here == null or _backdrop == null:
			return
		_place(_here, panel._state.current_well_id, true)
		var selected_id := panel._selected_well_id
		var show_selected := selected_id != panel._state.current_well_id and _backdrop.has_center(selected_id)
		_selected.visible = show_selected
		if show_selected:
			_place(_selected, selected_id, panel.can_reach(selected_id))
			_selected.modulate = Color(0.95, 0.68, 0.32) if panel.can_reach(selected_id) else Color(0.45, 0.42, 0.4)
		var route: Array[StringName] = []
		if show_selected:
			route = panel.route_to(selected_id)
		_place_dash(route)

	func _place(mark: Node2D, well_id: StringName, visible_mark: bool) -> void:
		mark.visible = visible_mark and _backdrop.has_center(well_id)
		if mark.visible:
			mark.position = _backdrop.center_of(well_id)

	func _place_dash(route: Array[StringName]) -> void:
		var curve := Curve2D.new()
		var ready := route.size() >= 2
		if ready:
			for well_id in route:
				if not _backdrop.has_center(well_id):
					ready = false
					break
				curve.add_point(_backdrop.center_of(well_id))
		if not ready or curve.point_count < 2:
			_dash.hide()
			return
		_dash.curve = curve
		_dash.show()
		var player := _dash.get_node("AnimationPlayer") as AnimationPlayer
		if not player.is_playing():
			player.play(&"run")


# 星空和全部航线只在尺寸或可达范围变化时提交一次。
class _MapBackdrop:
	extends Control

	var _canvas: _StarmapCanvas
	var _built_size := Vector2.ZERO
	var _built_range := -999
	var _stars: PackedVector2Array = PackedVector2Array()
	var _open_lanes: PackedVector2Array = PackedVector2Array()
	var _closed_lanes: PackedVector2Array = PackedVector2Array()
	var _centers: Dictionary = {}

	func _init(canvas: _StarmapCanvas) -> void:
		_canvas = canvas

	func rebuild() -> void:
		_built_size = Vector2.ZERO
		if size.x >= 10.0:
			_cache()
		queue_redraw()

	func has_center(well_id: StringName) -> bool:
		return _centers.has(well_id)

	func center_of(well_id: StringName) -> Vector2:
		return _centers[well_id]

	func _draw() -> void:
		if size.x < 10.0:
			return
		if _built_size != size or _built_range != _canvas._owner_panel.jump_range:
			_cache()
		for point in _stars:
			draw_circle(point, 1.1, Color(0.93, 0.88, 0.74, 0.28))
		# 不透明细线。半透明线在大量交叉处会叠亮。
		if not _closed_lanes.is_empty():
			draw_multiline(_closed_lanes, Color(0.1, 0.16, 0.18, 1.0), 1.0, false)
		if not _open_lanes.is_empty():
			draw_multiline(_open_lanes, Color(0.18, 0.45, 0.48, 1.0), 1.0, false)

	func _cache() -> void:
		var panel := _canvas._owner_panel
		if panel == null or panel._state == null:
			return
		var size_changed := _built_size != size
		_built_size = size
		_built_range = panel.jump_range
		if size_changed or _stars.is_empty():
			_stars = PackedVector2Array()
			var stars := RandomNumberGenerator.new()
			stars.seed = 4702
			for _i in 72:
				_stars.append(Vector2(stars.randf(), stars.randf()) * size)
		_open_lanes = PackedVector2Array()
		_closed_lanes = PackedVector2Array()
		_centers.clear()
		var wells: Dictionary = panel._state.wells
		for wid in wells:
			_centers[wid] = panel.well_screen_center(wid)
		var seen := {}
		for wid in wells:
			var well := wells[wid] as GravityWellDef
			for nid in well.connected_wells:
				if not _centers.has(nid):
					continue
				var key := "%s|%s" % [String(wid), String(nid)] if String(wid) < String(nid) else "%s|%s" % [String(nid), String(wid)]
				if seen.has(key):
					continue
				seen[key] = true
				var open := panel.can_reach(wid) and panel.can_reach(nid)
				var lane := _open_lanes if open else _closed_lanes
				lane.append(_centers[wid])
				lane.append(_centers[nid])
				if open:
					_open_lanes = lane
				else:
					_closed_lanes = lane
