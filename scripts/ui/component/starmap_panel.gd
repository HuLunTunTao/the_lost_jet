class_name StarmapPanel
extends Control

const LayoutSolver := preload("res://scripts/ui/component/starmap_layout.gd")
const WELL_SCENE := preload("res://scene/ui/component/tablet/app/starmap/well_node.tscn")
const MARK_SCENE := preload("res://scene/ui/component/tablet/app/starmap/well_mark.tscn")
const DASH_SCENE := preload("res://scene/ui/component/tablet/app/starmap/lane_dash.tscn")
const HERE := Color("7df4c0")
const TARGET := Color("ffc269")
const OPEN := Color("89d6ef")
const CLOSED := Color("52636e")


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
var _bounds: Rect2
var _positions: Dictionary
var _zoom := 1.0
var _zoom_start := 1.0
var _zoom_target := 1.0
var _zoom_anchor := Vector2.ZERO
var _pan_start := Vector2.ZERO
# 曲线由场景的 ZoomPlayer 控制，锚点是鼠标相对画布中心的位置。
var zoom_progress: float:
	set(value):
		zoom_progress = value
		_zoom = lerpf(_zoom_start, _zoom_target, value)
		_pan = _zoom_anchor - (_zoom_anchor - _pan_start) * (_zoom / _zoom_start)
		_layout_well_buttons()
var _pan := Vector2.ZERO


func setup(state: UniverseState, can_jump: bool, _embedded: bool = false, jump_range_hops: int = 1) -> void:
	_state = state
	_can_jump = can_jump
	_selected_well_id = state.current_well_id
	set_jump_range(jump_range_hops)


## 引擎跳数。正整数为有限距离，StarmapReach.UNLIMITED 表示不限。其它值保持原设置。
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


func route_to(well_id: StringName, preview: bool = false) -> Array[StringName]:
	_sync_reach()
	if _reach == null or (not preview and not can_reach(well_id)):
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
	var map_panel := $Layout/Chart/Map
	$Layout/Chart/Header/Home.pressed.connect(_center_here)
	$Layout/Chart/Header/Fit.pressed.connect(_fit_map)
	_detail_label = $Layout/Side/Details
	_jump_btn = $Layout/Side/Jump
	_jump_btn.pressed.connect(_on_jump_pressed)
	_map_canvas = _StarmapCanvas.new(self)
	_map_canvas.name = "MapCanvas"
	_map_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_canvas.resized.connect(_fit_map)
	map_panel.add_child(_map_canvas)
	_sync_reach()

	for wid in _state.wells:
		var def := _state.wells[wid] as GravityWellDef
		var btn := WELL_SCENE.instantiate() as Button
		btn.name = "WellBtn_%s" % String(wid)
		btn.tooltip_text = def.display_name
		btn.get_node("Caption").text = def.display_name
		var icon := btn.get_node("Icon") as TextureRect
		icon.texture = def.map_icon if def.map_icon else def.map_planet
		btn.pressed.connect(_select_well.bind(wid))
		_map_canvas.add_child(btn)
		_well_buttons[wid] = btn

		btn.focus_entered.connect(_select_well.bind(wid))
		if _can_jump and can_depart_to(wid) and _selected_well_id == _state.current_well_id:
			_selected_well_id = wid
	set_icons_visible(true)
	_refresh_selection()
	relayout()


## 手工坐标或布局方式变更后调用，不影响跳数和选中目标。
func relayout() -> void:
	_positions = LayoutSolver.arrange(_state.wells)
	var first := true
	for point: Vector2 in _positions.values():
		_bounds = Rect2(point, Vector2.ZERO) if first else _bounds.expand(point)
		first = false
	_fit_map()


func set_icons_visible(enabled: bool) -> void:
	for button: Button in _well_buttons.values():
		var icon := button.get_node("Icon") as TextureRect
		icon.visible = enabled and icon.texture != null
		button.get_node("Star").visible = not icon.visible
	_layout_well_buttons()


func get_frame_rect() -> Rect2:
	return get_global_rect()


func get_map_canvas() -> Control:
	return _map_canvas


func well_screen_center(well_id: StringName) -> Vector2:
	return _map_canvas.size * 0.5 + _map_offset(well_id) * _zoom + _pan


func _map_offset(well_id: StringName) -> Vector2:
	var point: Vector2 = _positions.get(well_id, _bounds.get_center())
	var extent := _bounds.size.max(Vector2(0.00001, 0.00001))
	var area := (_map_canvas.size - Vector2(200, 128)).max(Vector2.ONE)
	var offset := (point - _bounds.get_center()) / extent
	# 稀疏星图留出更大的边距，避免少量节点贴着画布边缘。
	return offset * area * (0.65 if _well_buttons.size() <= 12 else 1.0)


func _fit_map() -> void:
	$ZoomPlayer.stop(true)
	_zoom_target = 1.0
	_zoom = 1.0
	_pan = Vector2.ZERO
	_layout_well_buttons()
	_map_canvas.rebuild()


func _center_here() -> void:
	_cancel_zoom()
	_pan += _map_canvas.size * 0.5 - well_screen_center(_state.current_well_id)
	_layout_well_buttons()


func _zoom_at(point: Vector2, factor: float) -> void:
	var next := clampf(_zoom_target * factor, 1.0, 12.0)
	if is_equal_approx(next, _zoom_target):
		return
	_zoom_start = _zoom
	_zoom_target = next
	_pan_start = _pan
	_zoom_anchor = point - _map_canvas.size * 0.5
	$ZoomPlayer.stop(true)
	$ZoomPlayer.play(&"zoom")


func _cancel_zoom() -> void:
	$ZoomPlayer.stop(true)
	_zoom_target = _zoom


func _layout_well_content(wid: StringName, btn: Button) -> void:
	var important := wid == _selected_well_id or wid == _state.current_well_id
	btn.z_index = 1 if important else 0
	var caption := btn.get_node("Caption") as Label
	caption.visible = important or _well_buttons.size() <= 12 or _zoom >= 2.5
	var icon := btn.get_node("Icon") as TextureRect
	var diameter := 36.0
	if icon.visible:
		var factor := 1.55 if _well_buttons.size() <= 12 else clampf(sqrt(_zoom), 1.0, 1.55)
		diameter = roundf(44.0 * factor)
		icon.size = Vector2.ONE * diameter
	# 可点击区域与图标一致，名称保持原字号，不随行星放大。
	btn.size = Vector2.ONE * diameter
	caption.position = Vector2((diameter - caption.size.x) * 0.5, diameter + 5.0)
	if important and _selected_well_id != _state.current_well_id:
		var other := _selected_well_id if wid == _state.current_well_id else _state.current_well_id
		var delta := well_screen_center(other) - well_screen_center(wid)
		if absf(delta.x) < 70.0 and delta.y > 0.0 and delta.y < 80.0:
			caption.position.y = -caption.size.y - 14.0


func _layout_well_buttons() -> void:
	if not is_instance_valid(_map_canvas):
		return
	var visible_area := Rect2(Vector2(-100, -70), _map_canvas.size + Vector2(200, 140))
	for wid in _well_buttons:
		var btn := _well_buttons[wid] as Button
		if btn == null:
			continue
		var center := well_screen_center(wid)
		btn.visible = visible_area.has_point(center)
		if btn.visible:
			_layout_well_content(wid, btn)
			btn.position = center - btn.size * 0.5
	_map_canvas.move_view()


func _select_well(well_id: StringName) -> void:
	var changed := well_id != _selected_well_id
	_selected_well_id = well_id
	_refresh_selection()
	if _map_canvas != null:
		_map_canvas.refresh_motion()
	if changed:
		$AnimationPlayer.stop()
		$AnimationPlayer.play(&"detail_in")


func _show_portrait(well: GravityWellDef) -> void:
	var portrait := $Layout/Side/Portrait
	portrait.get_node("Artwork").texture = well.map_portrait
	var sky := portrait.get_node("Sky") as ColorRect
	var planet := portrait.get_node("Planet") as TextureRect
	var station := portrait.get_node("Station") as TextureRect
	sky.visible = well.map_portrait == null
	planet.visible = sky.visible and well.map_planet != null
	station.visible = sky.visible
	if not sky.visible:
		return
	var material := sky.material as ShaderMaterial
	var seed_value := int(well.well_id.hash())
	material.set_shader_parameter("sector", float(seed_value % 997))
	material.set_shader_parameter("sunlight", well.star_mid)
	material.set_shader_parameter("haze", well.planet_atmosphere)
	planet.texture = well.map_planet
	station.position = Vector2(44 + seed_value % 60, 76 + seed_value % 20) if planet.visible else Vector2(149, 49)


func _refresh_selection() -> void:
	var target := _state.wells.get(_selected_well_id) as GravityWellDef
	var current := _state.current_well()
	if target == null or current == null:
		return
	for wid in _well_buttons:
		var button := _well_buttons[wid] as Button
		var tint := OPEN if can_reach(wid) else CLOSED
		if wid == current.well_id:
			tint = HERE
		elif wid == _selected_well_id:
			tint = TARGET if can_reach(wid) else Color("d89060")
		button.get_node("Star").modulate = tint
		button.get_node("Icon").modulate = Color.WHITE if can_reach(wid) else Color(0.43, 0.46, 0.5)
		button.get_node("Caption").modulate = tint if tint != CLOSED else Color("96a7b0")
		_layout_well_content(wid, button)
	var capacity := "无限" if jump_range == StarmapReach.UNLIMITED else "%d 跳" % jump_range
	$Layout/Chart/Header/Range.text = "跃迁航程   %s" % capacity
	var danger_labels: Array[String] = ["安全（巡逻覆盖）", "中危（零星海盗）", "高危（海盗盘踞）"]
	var danger_text: String = danger_labels[clampi(target.danger_level, 0, 2)]
	var station_mode := "可步行空间站" if target.has_walkable_interior else "港口接驳终端"
	var distance := distance_to(target.well_id)
	var status := "当前所在"
	if distance < 0:
		status = "无航道连接"
	elif distance > 0:
		status = "%d 跳   ·   %s" % [distance, "引擎可达" if can_reach(target.well_id) else "超出航程"]
	_show_portrait(target)
	$Layout/Side/Destination.text = target.display_name
	$Layout/Side/Status.text = status
	$Layout/Side/Status.modulate = HERE if can_reach(target.well_id) else TARGET
	_detail_label.text = "%s\n\n主站点　%s\n设施　　%s\n危险度　%s\n\n%s" % [
		target.subtitle,
		target.station_name,
		station_mode,
		danger_text,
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
		_jump_btn.text = "仅支持相邻跃迁"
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
	var _route_line := Line2D.new()
	var _dash: Path2D
	var _players: Array[AnimationPlayer] = []

	func _init(owner_panel: StarmapPanel) -> void:
		_owner_panel = owner_panel

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_backdrop = _MapBackdrop.new(self)
		_backdrop.name = "Backdrop"
		add_child(_backdrop)
		_route_line.width = 2.0
		_route_line.antialiased = true
		add_child(_route_line)
		_here = StarmapPanel.MARK_SCENE.instantiate()
		_here.name = "Here"
		_here.modulate = StarmapPanel.HERE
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
		_players.append(_owner_panel.get_node("AnimationPlayer"))
		_players.append(_owner_panel.get_node("ZoomPlayer"))
		# 平板把时间缩到 0.2。场景动画按真实时间推进，无窗口测试不空转。
		set_process(DisplayServer.get_name() != "headless")

	func _draw() -> void:
		var stars := RandomNumberGenerator.new()
		stars.seed = 4702
		for i in 72:
			draw_circle(Vector2(stars.randf(), stars.randf()) * size, 1.1, Color(0.93, 0.88, 0.74, 0.28))

	func move_view() -> void:
		_backdrop.position = size * 0.5 + _owner_panel._pan
		_backdrop.scale = Vector2.ONE * _owner_panel._zoom
		refresh_motion()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMagnifyGesture:
			_owner_panel._zoom_at(event.position, event.factor)
		elif event is InputEventMouseButton and event.pressed:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				var ticks: float = event.factor if event.factor > 0.0 else 1.0
				var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				_owner_panel._zoom_at(event.position, pow(1.22, direction * ticks))
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_owner_panel._cancel_zoom()
			_owner_panel._pan += event.relative
			_owner_panel._layout_well_buttons()

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		var time_scale := Engine.time_scale
		if time_scale <= 0.0:
			return
		var step := delta / time_scale
		for player in _players:
			player.advance(step)

	func rebuild() -> void:
		_backdrop.rebuild()
		refresh_motion()

	func refresh_motion() -> void:
		var panel := _owner_panel
		if panel == null or _here == null or _backdrop == null:
			return
		_place(_here, panel._state.current_well_id, true)
		var selected_id := panel._selected_well_id
		var show_selected := selected_id != panel._state.current_well_id and _owner_panel._state.wells.has(selected_id)
		_place(_selected, selected_id, show_selected)
		var reachable := panel.can_reach(selected_id)
		_selected.modulate = StarmapPanel.TARGET if reachable else Color("d89060")
		var route: Array[StringName] = []
		if show_selected:
			route = panel.route_to(selected_id, true)
		_place_dash(route, reachable)

	func _place(mark: Node2D, well_id: StringName, visible_mark: bool) -> void:
		mark.visible = visible_mark and _owner_panel._state.wells.has(well_id)
		if mark.visible:
			mark.position = _owner_panel.well_screen_center(well_id)
			var button := _owner_panel._well_buttons.get(well_id) as Button
			if button:
				var icon := button.get_node("Icon") as TextureRect
				mark.scale = Vector2.ONE * (icon.size.x / 36.0) if icon.visible else Vector2.ONE

	func _place_dash(route: Array[StringName], reachable: bool) -> void:
		var curve := Curve2D.new()
		var ready := route.size() >= 2
		if ready:
			for well_id in route:
				if not _owner_panel._state.wells.has(well_id):
					ready = false
					break
				curve.add_point(_owner_panel.well_screen_center(well_id))
		_route_line.visible = ready
		_route_line.default_color = Color("f7bd67") if reachable else Color("926e55")
		_route_line.points = curve.get_baked_points() if ready else PackedVector2Array()
		if not ready or not reachable:
			_dash.hide()
			return
		_dash.curve = curve
		_dash.show()
		var player := _dash.get_node("AnimationPlayer") as AnimationPlayer
		if not player.is_playing():
			player.play(&"run")


# 航道坐标以画布中心为原点，平移和缩放只改变绘制变换。
class _MapBackdrop:
	extends Node2D

	var _canvas: _StarmapCanvas
	var _open_lanes := PackedVector2Array()
	var _closed_lanes := PackedVector2Array()

	func _init(canvas: _StarmapCanvas) -> void:
		_canvas = canvas

	func rebuild() -> void:
		_open_lanes.clear()
		_closed_lanes.clear()
		var panel := _canvas._owner_panel
		var wells := panel._state.wells
		var centers := {}
		for wid in wells:
			centers[wid] = panel._map_offset(wid)
		var seen := {}
		for wid in wells:
			var well := wells[wid] as GravityWellDef
			for nid in well.connected_wells:
				if not centers.has(nid):
					continue
				var key := [wid, nid] if String(wid) < String(nid) else [nid, wid]
				if seen.has(key):
					continue
				seen[key] = true
				if panel.can_reach(wid) and panel.can_reach(nid):
					_open_lanes.append(centers[wid])
					_open_lanes.append(centers[nid])
				else:
					_closed_lanes.append(centers[wid])
					_closed_lanes.append(centers[nid])
		queue_redraw()

	func _draw() -> void:
		# 负线宽让航线始终保持一个像素，不透明线避免交叉处叠亮。
		if not _closed_lanes.is_empty():
			draw_multiline(_closed_lanes, Color(0.1, 0.16, 0.18, 1.0), -1.0, false)
		if not _open_lanes.is_empty():
			draw_multiline(_open_lanes, Color(0.18, 0.45, 0.48, 1.0), -1.0, false)
