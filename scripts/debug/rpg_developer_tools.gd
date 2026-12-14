extends CanvasLayer

## 仅用于调试构建的 RPG 运行时工具；背景改动保留到离开当前重力井。
## 预设外观由对应场景负责；新增预设时在此登记，确保导出时也包含场景。
const CELESTIAL_PRESETS: Array[Dictionary] = [
	{"name": "蓝绿行星", "scene": preload("res://scene/vfx/celestial_presets/blue_world.tscn")},
	{"name": "赤铁行星", "scene": preload("res://scene/vfx/celestial_presets/rust_world.tscn")},
	{"name": "紫灰行星", "scene": preload("res://scene/vfx/celestial_presets/violet_world.tscn")},
	{"name": "金色恒星", "scene": preload("res://scene/vfx/celestial_presets/golden_star.tscn")},
	{"name": "橙红恒星", "scene": preload("res://scene/vfx/celestial_presets/red_star.tscn")},
	{"name": "蓝白恒星", "scene": preload("res://scene/vfx/celestial_presets/blue_star.tscn")},
]
const BODY_PROPERTIES: Array[String] = ["position", "body_diameter", "modulate", "visible"]
const PLANET_PROPERTIES: Array[String] = ["abyss_color", "ocean_color", "coast_color", "land_color", "highland_color", "ice_color", "cloud_dark_color", "cloud_bright_color", "atmosphere_inner_color", "atmosphere_outer_color", "cloud_cover", "cloud_shadows", "pixel_cells", "surface_cells", "surface_secondary", "animation_speed", "sun_direction"]
const STAR_PROPERTIES: Array[String] = ["dark_color", "mid_color", "bright_color", "glow_color", "corona_color", "pixel_cells", "noise_scale", "color_bands", "animation_speed"]

var ground: Node2D
var ship: Ship
var camera: Camera2D
var state: UniverseState
var free_camera: bool = false
var _open: bool = false
var _click_action: StringName = &""
var _panel: PanelContainer
var _dragging: bool = false
var _drag_offset: Vector2
var _status: Label
var _body_list: ItemList
var _body_editor: VBoxContainer
var _ship_editor: VBoxContainer
var _free_toggle: CheckButton
var _output: TextEdit
var _selected: Node2D
var _preset_selector: OptionButton
var _pending_preset: int = -1
var _original: Array[Dictionary] = []
var _original_background: Color
var _region_list_button: Button
var _region_popup: PanelContainer
var _region_overlay: Control
var _region_search: LineEdit
var _region_summary: Label
var _region_list: ItemList
var _region_detail: Label
var _region_confirm: Button


func setup(owner_ground: Node2D, player: Ship, view: Camera2D, session: UniverseState) -> void:
	ground = owner_ground
	ship = player
	camera = view
	state = session


func _ready() -> void:
	layer = 80
	_separate_celestial_layers()
	_snapshot_background()
	_build_ui()
	_panel.hide()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _exit_tree() -> void:
	if _open and PlayerInputService != null:
		PlayerInputService.pop_modal(&"developer_tools")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10:
		if _open or not PlayerInputService.has_open_modal():
			_set_open(not _open)
			get_viewport().set_input_as_handled()
		return
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _region_popup != null and _region_popup.visible:
			_close_region_popup()
		elif _click_action != &"":
			_click_action = &""
			_set_status("已取消点选")
		else:
			_set_open(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _click_action != &"":
		_handle_world_click(event.position)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _open or not free_camera or get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var movement := Vector2(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	if movement != Vector2.ZERO:
		camera.global_position += movement.normalized() * 900.0 * delta / camera.zoom.x


func _set_open(value: bool) -> void:
	_open = value
	_panel.visible = value
	_click_action = &""
	_dragging = false
	if value:
		PlayerInputService.push_modal(&"developer_tools")
		_refresh_ship()
		_refresh_bodies()
		_set_status("工具已打开 · 飞船输入已暂停")
	else:
		_close_region_popup()
		free_camera = false
		_free_toggle.set_pressed_no_signal(false)
		PlayerInputService.pop_modal(&"developer_tools")


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "DeveloperPanel"
	# 顶栏占据屏幕上缘，飞船 HUD 位于右侧；工具放在左下方保留两者可读。
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_panel.offset_left = 20
	_panel.offset_right = 600
	_panel.offset_top = 190
	_panel.offset_bottom = 950
	_panel.theme = _make_theme()
	_panel.add_theme_stylebox_override("panel", _box(Color("#0a141cf5"), Color("#42606b"), 18, 2))
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_constant_override("separation", 3)
	heading.mouse_filter = Control.MOUSE_FILTER_STOP
	heading.mouse_default_cursor_shape = Control.CURSOR_MOVE
	heading.tooltip_text = "拖动标题栏移动面板"
	heading.gui_input.connect(_on_header_input)
	header.add_child(heading)
	var eyebrow := Label.new()
	eyebrow.text = "DEV  /  FLIGHT LAB"
	eyebrow.add_theme_font_size_override("font_size", 14)
	eyebrow.add_theme_color_override("font_color", Color("#79c9bd"))
	eyebrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_child(eyebrow)
	var title := Label.new()
	title.text = "开发者工具"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color("#f4e8cc"))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_child(title)
	_button(header, "关闭  F10", func() -> void: _set_open(false))
	var status_box := PanelContainer.new()
	status_box.add_theme_stylebox_override("panel", _box(Color("#152932"), Color("#274650"), 10, 1))
	column.add_child(status_box)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", Color("#b4d2ce"))
	status_box.add_child(_status)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(tabs)
	var navigation := _tab(tabs, "导航")
	_section(navigation, "区域传送", "打开区域列表查询后直接跃迁；切换前同步当前舰船状态。")
	_region_list_button = _button(navigation, _region_button_text(), _open_region_popup)
	_section(navigation, "位置与视角", "在太空画面中点选目标，按 Esc 取消。")
	_button(navigation, "点击传送飞船", func() -> void:
		_click_action = &"teleport"
		_set_status("点击太空传送 · 边界外的位置会被限制")
	)
	var free := CheckButton.new()
	_free_toggle = free
	free.text = "自由视角（WASD 平移）"
	navigation.add_child(free)
	free.toggled.connect(func(on: bool) -> void: free_camera = on)
	_label(navigation, "视角缩放")
	var zoom := _spin(navigation, 0.2, 3.0, 0.05, camera.zoom.x)
	zoom.value_changed.connect(func(value: float) -> void: camera.zoom = Vector2(value, value))
	_button(navigation, "视角回到飞船", func() -> void: camera.global_position = ship.global_position)
	_ship_editor = _tab(tabs, "飞船")
	var background := _tab(tabs, "背景")
	_section(background, "星空与天体", "修改仅对当前区域生效，可随时还原。")
	_label(background, "星空底色（整片背景）")
	var sky := ColorPickerButton.new()
	sky.color = _background_color()
	sky.custom_minimum_size.y = 36
	background.add_child(sky)
	sky.color_changed.connect(func(color: Color) -> void: _set_background_color(color))
	_label(background, "天体：位置为各自视差层的局部坐标")
	_body_list = ItemList.new()
	_body_list.custom_minimum_size.y = 110
	background.add_child(_body_list)
	_body_list.item_selected.connect(func(index: int) -> void:
		_selected = instance_from_id(int(_body_list.get_item_metadata(index))) as Node2D
		_refresh_body_editor()
	)
	_label(background, "选择编辑器预设")
	_preset_selector = OptionButton.new()
	for preset in CELESTIAL_PRESETS:
		_preset_selector.add_item(preset.name)
	background.add_child(_preset_selector)
	_button(background, "点击太空放置所选天体", _begin_add)
	_body_editor = VBoxContainer.new()
	background.add_child(_body_editor)
	_button(background, "还原本区域背景", func() -> void:
		_restore_background()
		sky.color = _background_color()
	)
	_button(background, "生成并复制背景参数", _export_background)
	_output = TextEdit.new()
	_output.custom_minimum_size.y = 160
	_output.editable = false
	_output.placeholder_text = "导出后显示 Godot 节点参数，并复制到剪贴板。"
	background.add_child(_output)
	_build_region_popup()


func _build_region_popup() -> void:
	_region_overlay = Control.new()
	_region_overlay.name = "RegionPopupOverlay"
	_region_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_region_overlay.visible = false
	_region_overlay.gui_input.connect(_on_region_overlay_input)
	add_child(_region_overlay)
	_region_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_region_popup = PanelContainer.new()
	_region_popup.name = "RegionPopup"
	_region_popup.theme = _panel.theme
	_region_popup.add_theme_stylebox_override("panel", _box(Color("#0a141cf5"), Color("#42606b"), 18, 2))
	_region_popup.custom_minimum_size = Vector2(540.0, 520.0)
	_region_popup.visible = false
	add_child(_region_popup)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_region_popup.add_child(column)
	var title := Label.new()
	title.text = "区域列表"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#f4e8cc"))
	column.add_child(title)
	var hint := Label.new()
	hint.text = "可按区域名、定位、站点或 ID 查询；双击列表项可直接跃迁。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color("#9eb8b4"))
	column.add_child(hint)
	_region_search = LineEdit.new()
	_region_search.placeholder_text = "搜索区域"
	_region_search.clear_button_enabled = true
	_region_search.gui_input.connect(_on_region_search_input)
	_region_search.text_changed.connect(func(_text: String) -> void: _refresh_region_list())
	_region_search.text_submitted.connect(func(_text: String) -> void: _confirm_region_teleport())
	column.add_child(_region_search)
	_region_summary = Label.new()
	_region_summary.add_theme_font_size_override("font_size", 15)
	_region_summary.add_theme_color_override("font_color", Color("#9eb8b4"))
	column.add_child(_region_summary)
	_region_list = ItemList.new()
	_region_list.custom_minimum_size = Vector2(0.0, 260.0)
	_region_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_region_list.allow_reselect = true
	_region_list.item_selected.connect(func(_index: int) -> void: _update_region_detail())
	_region_list.item_activated.connect(_on_region_activated)
	column.add_child(_region_list)
	_region_detail = Label.new()
	_region_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_region_detail.add_theme_font_size_override("font_size", 16)
	_region_detail.add_theme_color_override("font_color", Color("#b4d2ce"))
	column.add_child(_region_detail)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	column.add_child(actions)
	_region_confirm = _button(actions, "跃迁到所选区域", _confirm_region_teleport)
	_region_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(actions, "关闭", _close_region_popup)


func _region_button_text() -> String:
	var current := state.current_well()
	return "选择区域…" if current == null else "选择区域…（当前：%s）" % current.display_name


func _open_region_popup() -> void:
	if not _open or _region_popup == null:
		return
	_click_action = &""
	if _region_list_button != null:
		_region_list_button.text = _region_button_text()
	_region_overlay.show()
	_region_popup.show()
	_region_popup.size = Vector2(540.0, 520.0)
	_region_search.text = ""
	_refresh_region_list()
	_position_region_popup()
	_region_search.grab_focus()
	_set_status("区域列表 · 输入关键词查询，双击或回车跃迁")


func _close_region_popup() -> void:
	if _region_popup != null:
		_region_popup.hide()
	if _region_overlay != null:
		_region_overlay.hide()
	if _region_search != null and _region_search.has_focus():
		_region_search.release_focus()


func _on_region_overlay_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_region_popup()
		get_viewport().set_input_as_handled()


func _on_region_search_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_close_region_popup()
		get_viewport().set_input_as_handled()


func _position_region_popup() -> void:
	if _region_popup == null or not _region_popup.visible or _region_list_button == null:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	var anchor := _region_list_button.get_global_rect()
	var popup_size := _region_popup.size
	var x := anchor.position.x
	var y := anchor.end.y + 6.0
	if x + popup_size.x > viewport_size.x:
		x = maxf(0.0, viewport_size.x - popup_size.x)
	if y + popup_size.y > viewport_size.y:
		y = maxf(0.0, anchor.position.y - popup_size.y - 6.0)
	_region_popup.position = Vector2(x, y)


func _refresh_region_list() -> void:
	if _region_list == null or _region_search == null:
		return
	var query := _region_search.text.strip_edges().to_lower()
	_region_list.clear()
	var matched := 0
	var selected_index := -1
	for well in state.wells.values():
		var definition := well as GravityWellDef
		if definition == null or not _region_matches(definition, query):
			continue
		var caption := "%s · %s" % [definition.display_name, definition.subtitle]
		if definition.well_id == state.current_well_id:
			caption = "（当前）" + caption
		_region_list.add_item(caption)
		var index := _region_list.item_count - 1
		_region_list.set_item_metadata(index, definition.well_id)
		_region_list.set_item_tooltip(index, "%s · %s" % [String(definition.well_id), definition.station_name])
		matched += 1
		if definition.well_id == state.current_well_id and selected_index < 0:
			selected_index = index
	if selected_index < 0 and matched > 0:
		selected_index = 0
	if selected_index >= 0:
		_region_list.select(selected_index)
	_region_summary.text = "共 %d 个区域，匹配 %d 个" % [state.wells.size(), matched]
	_update_region_detail()


func _region_matches(definition: GravityWellDef, query: String) -> bool:
	if query.is_empty():
		return true
	var fields: Array[String] = [
		definition.display_name,
		definition.subtitle,
		definition.station_name,
		String(definition.well_id),
		String(definition.station_id),
	]
	for field in fields:
		if field.to_lower().contains(query):
			return true
	return false


func _update_region_detail() -> void:
	if _region_list == null or _region_detail == null or _region_confirm == null:
		return
	var selected := _region_list.get_selected_items()
	if selected.is_empty():
		_region_detail.text = "没有匹配的区域，请调整关键词。" if _region_list.item_count == 0 else "请选择一个区域。"
		_region_confirm.disabled = true
		return
	var well_id := StringName(_region_list.get_item_metadata(selected[0]))
	var definition := state.wells.get(well_id) as GravityWellDef
	if definition == null:
		_region_detail.text = ""
		_region_confirm.disabled = true
		return
	var current := definition.well_id == state.current_well_id
	_region_detail.text = "站点：%s · 危险等级 %d%s" % [
		definition.station_name,
		definition.danger_level,
		"\n当前所在区域" if current else "",
	]
	_region_confirm.disabled = current


func _on_region_activated(index: int) -> void:
	_region_list.select(index)
	_update_region_detail()
	_confirm_region_teleport()


func _confirm_region_teleport() -> void:
	if _region_list == null:
		return
	var selected := _region_list.get_selected_items()
	if selected.is_empty():
		return
	var well_id := StringName(_region_list.get_item_metadata(selected[0]))
	_close_region_popup()
	_teleport_to_well(well_id)


func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	return box


func _box(background: Color, border: Color, padding: int, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(padding)
	return style


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")
	theme.default_font_size = 19
	theme.set_color("font_color", "Label", Color("#e2e9df"))
	for type in ["Button", "OptionButton"]:
		theme.set_stylebox("normal", type, _box(Color("#1a3039"), Color("#42616a"), 9))
		theme.set_stylebox("hover", type, _box(Color("#284b52"), Color("#78b9a8"), 9))
		theme.set_stylebox("pressed", type, _box(Color("#326158"), Color("#a5dec2"), 9))
		theme.set_color("font_color", type, Color("#e8eee4"))
		theme.set_color("font_hover_color", type, Color.WHITE)
		theme.set_color("font_pressed_color", type, Color.WHITE)
	theme.set_stylebox("panel", "TabContainer", _box(Color("#101f27"), Color("#2d4650"), 0))
	theme.set_stylebox("tab_selected", "TabContainer", _box(Color("#2b5555"), Color("#77b9a7"), 10))
	theme.set_stylebox("tab_unselected", "TabContainer", _box(Color("#162a32"), Color("#2d4650"), 10))
	theme.set_stylebox("tab_hovered", "TabContainer", _box(Color("#24434a"), Color("#588879"), 10))
	return theme


func _section(parent: Node, title: String, description: String) -> void:
	var heading := Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 22)
	heading.add_theme_color_override("font_color", Color("#f0c77f"))
	parent.add_child(heading)
	var detail := Label.new()
	detail.text = description
	detail.add_theme_font_size_override("font_size", 17)
	detail.add_theme_color_override("font_color", Color("#9eb8b4"))
	parent.add_child(detail)


func _label(parent: Node, caption: String) -> void:
	var label := Label.new()
	label.text = caption
	if parent is HBoxContainer:
		label.custom_minimum_size.x = 120
	parent.add_child(label)


func _button(parent: Node, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 40
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _spin(parent: Node, minimum: float, maximum: float, step: float, value: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = value
	spin.allow_greater = true
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.custom_minimum_size.x = 160
	parent.add_child(spin)
	return spin


func _set_status(message: String) -> void:
	_status.text = message


func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if _dragging:
			_drag_offset = get_viewport().get_mouse_position() - _panel.position
	elif event is InputEventMouseMotion and _dragging:
		_panel.position = get_viewport().get_mouse_position() - _drag_offset
		_clamp_panel()


func _clamp_panel() -> void:
	if _panel == null:
		return
	var available := get_viewport().get_visible_rect().size - _panel.size
	_panel.position = Vector2(
		clampf(_panel.position.x, 0.0, maxf(0.0, available.x)),
		clampf(_panel.position.y, 0.0, maxf(0.0, available.y))
	)


func _on_viewport_resized() -> void:
	_clamp_panel()
	if _region_popup != null and _region_popup.visible:
		_position_region_popup()


func _handle_world_click(screen: Vector2) -> void:
	if _click_action == &"teleport":
		var target := ground.get_global_transform_with_canvas().affine_inverse() * screen
		if target.length() > 2450.0:
			target = target.normalized() * 2450.0
		ship.global_position = ground.to_global(target)
		ship.velocity = Vector2.ZERO
		_set_status("已传送至 %s" % str(target.round()))
	elif _click_action == &"add_body" and _pending_preset >= 0 and _pending_preset < CELESTIAL_PRESETS.size():
		var scene := CELESTIAL_PRESETS[_pending_preset].scene as PackedScene
		var body := scene.instantiate() as Node2D
		var parent := _create_body_layer(_body_parent(body is SpacePlanet))
		parent.scroll_scale = Vector2.ONE
		parent.add_child(body, true)
		body.position = parent.get_global_transform_with_canvas().affine_inverse() * screen
		_selected = body
		_refresh_bodies()
		_set_status("已添加天体；位置使用视差层坐标")
	_click_action = &""


func _teleport_to_well(well_id: StringName) -> void:
	if well_id == state.current_well_id or not state.wells.has(well_id):
		return
	_close_region_popup()
	_sync_ship_state()
	if RpgSession.enter_gravity_well(well_id, &"jump_gate"):
		_set_open(false)
	else:
		_set_status("无法传送到区域：%s" % String(well_id))


func _sync_ship_state() -> void:
	if is_instance_valid(ship) and not ship.is_dead:
		state.active_ship_hp = clampi(ship.hp, 1, ship.hp_max)
		state.weapons_armed = ship.weapons_armed
		state.active_ship_weapon_ammo = ship.export_weapon_ammo()


func _begin_add() -> void:
	_pending_preset = _preset_selector.selected
	_click_action = &"add_body"
	_set_status("点击面板外的太空放置天体；Esc 取消")


func _body_parent(planet: bool) -> Parallax2D:
	return ground.get_node("CelestialLayer/PlanetParallax" if planet else "CelestialLayer/StarParallax") as Parallax2D


func _create_body_layer(template: Parallax2D) -> Parallax2D:
	var parent := Parallax2D.new()
	parent.name = "BodyParallax"
	parent.scroll_scale = template.scroll_scale
	parent.scroll_offset = template.scroll_offset
	parent.position = template.position
	parent.set_meta("developer_celestial_layer", true)
	ground.get_node("CelestialLayer").add_child(parent, true)
	return parent


func _separate_celestial_layers() -> void:
	# 每层只容纳一个天体，旧场景里的第一颗继续使用原有节点路径。
	for parent in [_body_parent(true), _body_parent(false)]:
		var found := false
		for child in parent.get_children():
			if child is SpacePlanet or child is SpaceStar:
				if not found:
					found = true
				else:
					var position_before := (child as Node2D).position
					parent.remove_child(child)
					_create_body_layer(parent).add_child(child)
					(child as Node2D).position = position_before


func _bodies() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for parent in ground.get_node("CelestialLayer").get_children():
		if parent is Parallax2D:
			for child in parent.get_children():
				if child is SpacePlanet or child is SpaceStar:
					result.append(child as Node2D)
	return result


func _remove_body(body: Node2D) -> void:
	var parent := body.get_parent() as Parallax2D
	parent.remove_child(body)
	body.queue_free()
	if parent.get_meta("developer_celestial_layer", false):
		parent.get_parent().remove_child(parent)
		parent.queue_free()


func _properties(body: Node2D) -> Array[String]:
	var result: Array[String] = BODY_PROPERTIES.duplicate()
	result.append_array(PLANET_PROPERTIES if body is SpacePlanet else STAR_PROPERTIES)
	return result


func _background_color() -> Color:
	var bg := ground.get_node("BackgroundLayer/SpaceBackground") as SpaceBackground
	return bg.shader_material().get_shader_parameter("bg_color") as Color


func _set_background_color(color: Color) -> void:
	var bg := ground.get_node("BackgroundLayer/SpaceBackground") as SpaceBackground
	bg.shader_material().set_shader_parameter("bg_color", color)
	bg.request_bake()


func _snapshot_background() -> void:
	_original_background = _background_color()
	for body in _bodies():
		var properties := {}
		for property in _properties(body):
			properties[property] = body.get(property)
		var source := body.scene_file_path
		if source.is_empty():
			source = "res://scene/vfx/planet.tscn" if body is SpacePlanet else "res://scene/vfx/star.tscn"
		var parent := body.get_parent() as Parallax2D
		_original.append({"scene": source, "name": body.name, "planet": body is SpacePlanet, "properties": properties,
			"base_layer": parent == _body_parent(body is SpacePlanet), "scroll_scale": parent.scroll_scale,
			"scroll_offset": parent.scroll_offset, "layer_position": parent.position})


func _restore_background() -> void:
	_selected = null
	for body in _bodies():
		_remove_body(body)
	for entry in _original:
		var scene := load(entry.scene) as PackedScene
		if scene == null:
			push_error("无法恢复天体场景：%s" % entry.scene)
			continue
		var body := scene.instantiate() as Node2D
		body.name = entry.name
		var parent := _body_parent(entry.planet)
		if not entry.base_layer:
			parent = _create_body_layer(parent)
		parent.scroll_scale = entry.scroll_scale
		parent.scroll_offset = entry.scroll_offset
		parent.position = entry.layer_position
		parent.add_child(body)
		for property in entry.properties:
			body.set(property, entry.properties[property])
	_set_background_color(_original_background)
	_selected = null
	_refresh_bodies()
	_set_status("已恢复进入重力井时的背景")


func _refresh_bodies() -> void:
	_body_list.clear()
	var selected_index := -1
	for body in _bodies():
		var index := _body_list.item_count
		_body_list.add_item("%s · %s" % ["行星" if body is SpacePlanet else "恒星", body.name])
		_body_list.set_item_metadata(index, body.get_instance_id())
		if body == _selected:
			selected_index = index
	if selected_index >= 0:
		_body_list.select(selected_index)
	_refresh_body_editor()


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _refresh_body_editor() -> void:
	_clear(_body_editor)
	if not is_instance_valid(_selected):
		_label(_body_editor, "选择一个天体以编辑")
		return
	var body := _selected
	for axis in [0, 1]:
		var row := HBoxContainer.new()
		_body_editor.add_child(row)
		_label(row, "局部 X" if axis == 0 else "局部 Y")
		var coordinate := _spin(row, -100000.0, 100000.0, 10.0, body.position[axis])
		coordinate.allow_lesser = true
		coordinate.value_changed.connect(func(value: float) -> void:
			if is_instance_valid(body):
				var pos := body.position
				pos[axis] = value
				body.position = pos
		)
	var diameter_row := HBoxContainer.new()
	_body_editor.add_child(diameter_row)
	_label(diameter_row, "直径")
	var diameter := _spin(diameter_row, 32.0, 10000.0, 10.0, body.get("body_diameter"))
	diameter.value_changed.connect(func(value: float) -> void:
		if is_instance_valid(body): body.set("body_diameter", value)
	)
	var parallax := body.get_parent() as Parallax2D
	_label(_body_editor, "独立视差倍率（默认 1，0 为远景）")
	for axis in [0, 1]:
		var row := HBoxContainer.new()
		_body_editor.add_child(row)
		_label(row, "视差 X" if axis == 0 else "视差 Y")
		var factor := _spin(row, -2.0, 2.0, 0.01, parallax.scroll_scale[axis])
		factor.allow_lesser = true
		factor.value_changed.connect(func(value: float) -> void:
			if is_instance_valid(parallax):
				var scale := parallax.scroll_scale
				scale[axis] = value
				parallax.scroll_scale = scale
		)
	_button(_body_editor, "删除天体", func() -> void:
		if is_instance_valid(body):
			_selected = null
			_remove_body(body)
			_refresh_bodies()
	)


func _export_background() -> void:
	var lines := PackedStringArray(["# 重力井：%s；每个天体各自使用一个 Parallax2D。" % state.current_well_id, "# 星空 BackgroundLayer/SpaceBackground：", "bg_color = %s" % var_to_str(_background_color())])
	for body in _bodies():
		var parent := body.get_parent() as Parallax2D
		var source := body.scene_file_path
		if source.is_empty():
			source = "res://scene/vfx/planet.tscn" if body is SpacePlanet else "res://scene/vfx/star.tscn"
		lines.append("\n# %s 的视差层：%s" % [body.name, parent.name])
		lines.append("scroll_scale = %s" % var_to_str(parent.scroll_scale))
		lines.append("scroll_offset = %s" % var_to_str(parent.scroll_offset))
		lines.append("position = %s" % var_to_str(parent.position))
		lines.append("# %s  场景：%s；位置相对于上述视差层" % [body.name, source])
		var properties: Array[String] = ["position", "body_diameter"]
		# 现有区域天体由重力井配置覆写颜色；保留这些值才能在编辑器中复现。
		if not source.begins_with("res://scene/vfx/celestial_presets/"):
			properties = _properties(body)
		for property in properties:
			lines.append("%s = %s" % [property, var_to_str(body.get(property))])
	_output.text = "\n".join(lines)
	DisplayServer.clipboard_set(_output.text)
	_set_status("已复制当前天体参数")


func _refresh_ship() -> void:
	_clear(_ship_editor)
	if not is_instance_valid(ship) or ship.is_dead:
		_label(_ship_editor, "当前没有可编辑的玩家飞船")
		return
	_section(_ship_editor, "飞船状态", "数值即时生效；配装保留在当前会话。")
	var fuel_row := HBoxContainer.new()
	_ship_editor.add_child(fuel_row)
	_label(fuel_row, "燃料")
	var fuel := _spin(fuel_row, 0.0, ship.fuel_amount_max, 1.0, ship.fuel_amount)
	fuel.allow_greater = false
	fuel.value_changed.connect(func(value: float) -> void: ship.fuel_amount = value)
	var fuel_max_row := HBoxContainer.new()
	_ship_editor.add_child(fuel_max_row)
	_label(fuel_max_row, "燃料上限")
	var fuel_max := _spin(fuel_max_row, 1.0, 100000.0, 1.0, ship.fuel_amount_max)
	fuel_max.value_changed.connect(func(value: float) -> void:
		ship.fuel_amount_max = value
		ship.fuel_amount = minf(ship.fuel_amount, value)
		ship.loadout.fuel_amount_max = value
		state.active_loadout().fuel_amount_max = value
		fuel.max_value = value
		fuel.set_value_no_signal(ship.fuel_amount)
	)
	var unlimited_fuel := CheckButton.new()
	unlimited_fuel.text = "无限燃料（当前场景）"
	unlimited_fuel.button_pressed = ship.infinite_fuel
	_ship_editor.add_child(unlimited_fuel)
	unlimited_fuel.toggled.connect(func(value: bool) -> void: ship.infinite_fuel = value)
	var unlimited_ammo := CheckButton.new()
	unlimited_ammo.text = "无限弹药（当前场景）"
	unlimited_ammo.button_pressed = ship.infinite_ammo
	_ship_editor.add_child(unlimited_ammo)
	unlimited_ammo.toggled.connect(func(value: bool) -> void: ship.infinite_ammo = value)
	_section(_ship_editor, "武器槽位", "只列出当前硬点接受的武器规格。")
	for i in ship.weapon_slots.size():
		var slot := ship.weapon_slots[i]
		_label(_ship_editor, "槽位 %s · 可装规格：%s" % ["QWER"[i], ", ".join(_size_names(slot))])
		var choices := OptionButton.new()
		choices.add_item("保持当前")
		choices.add_item("卸下武器")
		var definitions: Array[WeaponLoadout] = []
		for item in state.weapon_shop:
			var definition := item.get("loadout") as WeaponLoadout
			if definition != null and slot.can_accept(definition):
				definitions.append(definition)
				choices.add_item(definition.display_name)
		_ship_editor.add_child(choices)
		choices.item_selected.connect(func(index: int) -> void:
			if index == 0: return
			var definition: WeaponLoadout = null if index == 1 else definitions[index - 2].duplicate(true) as WeaponLoadout
			slot.apply_definition(definition)
			ship.loadout.weapons[i] = definition
			state.active_loadout().weapons[i] = definition.duplicate(true) as WeaponLoadout if definition != null else null
			state.active_ship_weapon_ammo = ship.export_weapon_ammo()
			_refresh_ship.call_deferred()
		)
		if is_instance_valid(slot.weapon):
			var weapon := slot.weapon
			_label(_ship_editor, "当前：%s" % String(weapon.get("display_name")))
			var ammo_row := HBoxContainer.new()
			_ship_editor.add_child(ammo_row)
			_label(ammo_row, "弹药")
			var ammo := _spin(ammo_row, 0, weapon.max_ammo, 1, weapon.ammo)
			ammo.allow_greater = false
			ammo.value_changed.connect(func(value: float) -> void:
				if is_instance_valid(weapon):
					weapon.restore_ammo(int(value))
					state.active_ship_weapon_ammo = ship.export_weapon_ammo()
			)
			var max_row := HBoxContainer.new()
			_ship_editor.add_child(max_row)
			_label(max_row, "弹药上限")
			var ammo_max := _spin(max_row, 1, 100000, 1, weapon.max_ammo)
			ammo_max.value_changed.connect(func(value: float) -> void:
				if is_instance_valid(weapon):
					weapon.max_ammo = int(value)
					weapon.restore_ammo(mini(weapon.ammo, weapon.max_ammo))
					ship.loadout.weapons[i].max_ammo = int(value)
					state.active_loadout().weapons[i].max_ammo = int(value)
					state.active_ship_weapon_ammo = ship.export_weapon_ammo()
					ammo.max_value = value
					ammo.set_value_no_signal(weapon.ammo)
			)
			for property in ["damage", "cooldown"]:
				var stat_row := HBoxContainer.new()
				_ship_editor.add_child(stat_row)
				_label(stat_row, "伤害" if property == "damage" else "冷却（秒）")
				var definition := ship.loadout.weapons[i]
				var stat := _spin(stat_row, 0.0 if property == "damage" else 0.01, 100000.0, 1.0 if property == "damage" else 0.05, float(definition.get(property)))
				stat.value_changed.connect(func(value: float) -> void:
					if not is_instance_valid(weapon): return
					var changed: Variant = int(value) if property == "damage" else value
					definition.set(property, changed)
					state.active_loadout().weapons[i].set(property, changed)
					var remaining := weapon.ammo
					slot.apply_definition(definition)
					slot.weapon.restore_ammo(remaining)
				)


func _size_names(slot: WeaponSlot) -> PackedStringArray:
	var names := PackedStringArray()
	for size in slot.accepted_sizes:
		names.append(RpgCatalog.size_label(size))
	return names
