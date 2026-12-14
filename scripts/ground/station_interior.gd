class_name StationInterior
extends Node2D

## 启明港 2D 俯视角空间站：三分区连通布局（机库停机坪 / 商业中庭与咖啡孵化器 / 酒馆佣兵吧台）。

const AVATAR_SCENE: PackedScene = preload("res://scene/entity/rpg/station_avatar.tscn")
const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")

const MAP_WIDTH: float = 1920.0
const MAP_HEIGHT: float = 820.0
const WALL_THICKNESS: float = 28.0

const HANGAR_SPAWN: Vector2 = Vector2(360.0, 490.0)
const ATRIUM_SPAWN: Vector2 = Vector2(960.0, 500.0)
const LOUNGE_SPAWN: Vector2 = Vector2(1540.0, 500.0)

@onready var _world_root: Node2D = $WorldRoot
@onready var _ui_layer: CanvasLayer = $UiLayer

var _state: UniverseState
var _avatar: StationAvatar
var _ship_pad: StationInteractable
var _interactables: Dictionary = {}

var _active_modal: Control = null
var _active_modal_id: StringName = &""
var _modal_root: Control
var _status_label: Label
var _quest_label: Label
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _toast_label: Label
var _toast_time: float = 0.0


func _ready() -> void:
	PlayerInputService.set_base_mode(PlayerInputService.InputMode.STATION_WALK)
	_state = RpgSession.ensure_state()
	_state.current_well_id = &"qiming_hub"
	_state.docked_station_id = &"qiming_station"
	_build_station_geometry()
	_spawn_interactables()
	_spawn_avatar()
	_build_hud()
	_refresh_ship_pad_preview()
	_refresh_hud()
	_show_toast("已停靠启明综合空间站：WASD 走动，[F] 与 NPC/柜台/飞船交互")
	queue_redraw()


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time = maxf(0.0, _toast_time - delta)
		if _toast_label != null:
			_toast_label.visible = _toast_time > 0.0


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var mode := PlayerInputService.current_mode()
	if key.keycode == KEY_ESCAPE:
		if mode == PlayerInputService.InputMode.UI_MODAL:
			_mark_input_handled()
			close_active_modal()
		return
	if mode != PlayerInputService.InputMode.STATION_WALK:
		return
	if key.keycode == KEY_F and is_instance_valid(_avatar) and is_instance_valid(_avatar.nearest_interactable):
		_mark_input_handled()
		trigger_interactable(_avatar.nearest_interactable.interact_id)


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func get_avatar() -> StationAvatar:
	return _avatar


func get_interactable(interact_id: StringName) -> StationInteractable:
	return _interactables.get(interact_id) as StationInteractable


func trigger_interactable(interact_id: StringName) -> void:
	match interact_id:
		&"ship_pad":
			RpgSession.undock_to_well()
		&"npc_lingyin":
			_open_lingyin_dialogue()
		&"trade_desk":
			_open_trade_panel()
		&"npc_xingjian":
			_open_xingjian_dialogue()
		&"news_board":
			_open_news_board()
		&"npc_ajiu":
			_open_ajiu_dialogue()
		&"npc_bailu":
			_open_bailu_dialogue()


func close_active_modal() -> void:
	if _active_modal != null and is_instance_valid(_active_modal):
		_active_modal.queue_free()
	_active_modal = null
	var closing_id := _active_modal_id
	_active_modal_id = &""
	if closing_id != &"":
		PlayerInputService.pop_modal(closing_id)
	_refresh_ship_pad_preview()
	_refresh_hud()
	if is_instance_valid(_avatar):
		_on_nearest_interactable_changed(_avatar.nearest_interactable)


func _draw() -> void:
	# 深空底色与三个功能区地面
	draw_rect(Rect2(Vector2(-320.0, -240.0), Vector2(MAP_WIDTH + 640.0, MAP_HEIGHT + 480.0)), Color(0.02, 0.03, 0.06, 1.0), true)
	draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(640.0, MAP_HEIGHT)), Color(0.07, 0.10, 0.16, 1.0), true)
	draw_rect(Rect2(Vector2(640.0, 0.0), Vector2(640.0, MAP_HEIGHT)), Color(0.08, 0.12, 0.18, 1.0), true)
	draw_rect(Rect2(Vector2(1280.0, 0.0), Vector2(640.0, MAP_HEIGHT)), Color(0.11, 0.08, 0.15, 1.0), true)

	# 地面网格线
	var grid_color := Color(0.28, 0.45, 0.65, 0.12)
	for x in range(0, int(MAP_WIDTH) + 1, 64):
		draw_line(Vector2(float(x), 0.0), Vector2(float(x), MAP_HEIGHT), grid_color, 1.0)
	for y in range(0, int(MAP_HEIGHT) + 1, 64):
		draw_line(Vector2(0.0, float(y)), Vector2(MAP_WIDTH, float(y)), grid_color, 1.0)

	# 走廊通道地毯高亮
	draw_rect(Rect2(Vector2(590.0, 410.0), Vector2(100.0, 170.0)), Color(0.22, 0.65, 0.85, 0.18), true)
	draw_rect(Rect2(Vector2(1230.0, 410.0), Vector2(100.0, 170.0)), Color(0.85, 0.52, 0.92, 0.18), true)

	# 外墙与隔断墙可视化
	var wall_fill := Color(0.16, 0.22, 0.32, 1.0)
	var wall_edge := Color(0.35, 0.72, 0.95, 0.65)
	for rect in _wall_rects():
		draw_rect(rect, wall_fill, true)
		draw_rect(rect, wall_edge, false, 2.0)


func _wall_rects() -> Array[Rect2]:
	return [
		Rect2(Vector2(0.0, 0.0), Vector2(MAP_WIDTH, WALL_THICKNESS)),
		Rect2(Vector2(0.0, MAP_HEIGHT - WALL_THICKNESS), Vector2(MAP_WIDTH, WALL_THICKNESS)),
		Rect2(Vector2(0.0, 0.0), Vector2(WALL_THICKNESS, MAP_HEIGHT)),
		Rect2(Vector2(MAP_WIDTH - WALL_THICKNESS, 0.0), Vector2(WALL_THICKNESS, MAP_HEIGHT)),
		# 机库 <-> 中庭隔墙（中间留 170px 宽通道）
		Rect2(Vector2(628.0, WALL_THICKNESS), Vector2(24.0, 382.0)),
		Rect2(Vector2(628.0, 580.0), Vector2(24.0, MAP_HEIGHT - 580.0 - WALL_THICKNESS)),
		# 中庭 <-> 酒馆隔墙
		Rect2(Vector2(1268.0, WALL_THICKNESS), Vector2(24.0, 382.0)),
		Rect2(Vector2(1268.0, 580.0), Vector2(24.0, MAP_HEIGHT - 580.0 - WALL_THICKNESS)),
	]


func _build_station_geometry() -> void:
	var walls := StaticBody2D.new()
	walls.name = "StationWalls"
	walls.collision_layer = 4
	walls.collision_mask = 0
	for rect in _wall_rects():
		var col := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = rect.size
		col.shape = shape
		col.position = rect.position + rect.size * 0.5
		walls.add_child(col)
	_world_root.add_child(walls)

	_add_zone_sign("01 · 停机坪 / 机库区", Vector2(320.0, 62.0), Color(0.38, 0.88, 1.0, 1.0))
	_add_zone_sign("02 · 商业中庭 / 联合办公咖啡区", Vector2(960.0, 62.0), Color(0.52, 0.96, 0.72, 1.0))
	_add_zone_sign("03 · 霓虹酒馆 / 佣兵吧台", Vector2(1600.0, 62.0), Color(1.0, 0.65, 0.88, 1.0))


func _add_zone_sign(text: String, center_pos: Vector2, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.position = center_pos - Vector2(240.0, 18.0)
	lbl.size = Vector2(480.0, 36.0)
	lbl.add_theme_font_override("font", UI_FONT)
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", color)
	_world_root.add_child(lbl)


func _spawn_interactables() -> void:
	_ship_pad = _create_interactable(
		&"ship_pad",
		"我的飞船（登舰出港）",
		"登舰出港",
		StationInteractable.Kind.SHIP_PAD,
		Vector2(240.0, 290.0),
		Color(0.35, 0.9, 1.0, 1.0),
		0,
		Color.WHITE,
		118.0
	)
	_create_interactable(
		&"npc_lingyin",
		"改装娘 · 铃音",
		"对话 / 飞船改装",
		StationInteractable.Kind.NPC,
		Vector2(470.0, 290.0),
		Color(1.0, 0.76, 0.35, 1.0),
		0,
		Color(1.0, 0.92, 0.82, 1.0)
	)
	_create_interactable(
		&"trade_desk",
		"启明港大宗交易所",
		"买卖大宗商品",
		StationInteractable.Kind.TRADE_DESK,
		Vector2(860.0, 260.0),
		Color(0.45, 0.96, 0.76, 1.0),
		0,
		Color.WHITE,
		92.0
	)
	_create_interactable(
		&"npc_xingjian",
		"创业少女 · 星见",
		"聊 BP / 接供货单",
		StationInteractable.Kind.NPC,
		Vector2(1090.0, 320.0),
		Color(0.68, 0.84, 1.0, 1.0),
		3,
		Color(0.88, 0.94, 1.0, 1.0)
	)
	_create_interactable(
		&"news_board",
		"星网资讯与行情大屏",
		"查看行情与快讯",
		StationInteractable.Kind.NEWS_BOARD,
		Vector2(960.0, 680.0),
		Color(0.82, 0.62, 1.0, 1.0),
		0,
		Color.WHITE,
		92.0
	)
	_create_interactable(
		&"npc_ajiu",
		"酒馆情报贩 · 阿九",
		"接赏金清剿单",
		StationInteractable.Kind.NPC,
		Vector2(1470.0, 280.0),
		Color(1.0, 0.54, 0.62, 1.0),
		0,
		Color(1.0, 0.86, 0.88, 1.0)
	)
	_create_interactable(
		&"npc_bailu",
		"王牌僚机 · 白露",
		"招募编队跟随",
		StationInteractable.Kind.NPC,
		Vector2(1700.0, 340.0),
		Color(0.55, 0.92, 1.0, 1.0),
		3,
		Color(0.82, 0.96, 1.0, 1.0)
	)


func _create_interactable(
		id: StringName,
		title: String,
		prompt: String,
		kind: StationInteractable.Kind,
		pos: Vector2,
		accent: Color,
		facing_row: int,
		tint: Color,
		radius: float = 82.0
	) -> StationInteractable:
	var item := StationInteractable.new()
	item.name = String(id)
	item.interact_id = id
	item.display_name = title
	item.action_prompt = prompt
	item.kind = kind
	item.position = pos
	item.accent_color = accent
	item.facing_row = facing_row
	item.sprite_tint = tint
	item.interact_radius = radius
	_world_root.add_child(item)
	_interactables[id] = item
	return item


func _spawn_avatar() -> void:
	_avatar = AVATAR_SCENE.instantiate() as StationAvatar
	_avatar.name = "StationAvatar"
	_avatar.position = HANGAR_SPAWN
	_avatar.nearest_interactable_changed.connect(_on_nearest_interactable_changed)
	_world_root.add_child(_avatar)
	var cam := _avatar.get_node_or_null("Camera2D") as Camera2D
	if cam != null:
		cam.limit_left = -80
		cam.limit_top = -80
		cam.limit_right = int(MAP_WIDTH) + 80
		cam.limit_bottom = int(MAP_HEIGHT) + 80
		cam.make_current()


func _build_hud() -> void:
	_ui_layer.layer = 20

	var top_bar := PanelContainer.new()
	top_bar.name = "StationTopBar"
	top_bar.position = Vector2(20.0, 18.0)
	top_bar.custom_minimum_size = Vector2(1420.0, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.06, 0.12, 0.88)
	style.border_color = Color(0.32, 0.78, 0.96, 0.75)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	top_bar.add_theme_stylebox_override("panel", style)
	_ui_layer.add_child(top_bar)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	top_bar.add_child(hbox)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 4)
	hbox.add_child(info_col)

	_status_label = Label.new()
	_status_label.add_theme_font_override("font", UI_FONT)
	_status_label.add_theme_font_size_override("font_size", 21)
	_status_label.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0, 1.0))
	info_col.add_child(_status_label)

	_quest_label = Label.new()
	_quest_label.add_theme_font_override("font", UI_FONT)
	_quest_label.add_theme_font_size_override("font_size", 17)
	_quest_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48, 1.0))
	info_col.add_child(_quest_label)

	_add_nav_button(hbox, "瞬移:机库", func() -> void: _avatar.teleport_to(HANGAR_SPAWN))
	_add_nav_button(hbox, "瞬移:中庭", func() -> void: _avatar.teleport_to(ATRIUM_SPAWN))
	_add_nav_button(hbox, "瞬移:酒馆", func() -> void: _avatar.teleport_to(LOUNGE_SPAWN))
	_add_nav_button(hbox, "登舰出港", func() -> void: RpgSession.undock_to_well())
	_add_nav_button(hbox, "返回标题", func() -> void: SceneManager.change_scene("start_page"))

	_prompt_panel = PanelContainer.new()
	var pstyle := style.duplicate() as StyleBoxFlat
	pstyle.border_color = Color(1.0, 0.78, 0.3, 0.95)
	_prompt_panel.add_theme_stylebox_override("panel", pstyle)
	_prompt_panel.visible = false
	_ui_layer.add_child(_prompt_panel)
	_prompt_panel.anchor_left = 0.5
	_prompt_panel.anchor_right = 0.5
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_left = -280.0
	_prompt_panel.offset_right = 280.0
	_prompt_panel.offset_top = -124.0
	_prompt_panel.offset_bottom = -64.0

	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_override("font", UI_FONT)
	_prompt_label.add_theme_font_size_override("font_size", 24)
	_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72, 1.0))
	_prompt_panel.add_child(_prompt_label)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_override("font", UI_FONT)
	_toast_label.add_theme_font_size_override("font_size", 20)
	_toast_label.add_theme_color_override("font_color", Color(0.55, 0.98, 0.84, 1.0))
	_toast_label.visible = false
	_ui_layer.add_child(_toast_label)
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.offset_left = -460.0
	_toast_label.offset_right = 460.0
	_toast_label.offset_top = 122.0
	_toast_label.offset_bottom = 160.0

	_modal_root = Control.new()
	_modal_root.name = "StationModalRoot"
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(_modal_root)
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _add_nav_button(parent: HBoxContainer, label: String, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.add_theme_font_override("font", UI_FONT)
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(cb)
	parent.add_child(btn)


func _refresh_ship_pad_preview() -> void:
	if _ship_pad == null or _state == null:
		return
	var info := _state.active_ship_info()
	var frames_path := String(info.get("frames_path", RpgCatalog.FIGHTER_FRAMES_PATH))
	_ship_pad.set_ship_preview(frames_path, _state.active_ship_id == &"battlecruiser")


func _refresh_hud() -> void:
	if _status_label == null or _state == null:
		return
	var ship_name := String(_state.active_ship_info().get("name", "战机"))
	_status_label.text = "启明综合空间站  |  座驾: %s  |  信用点: %d  |  货舱: %d/%d  |  编队: %d" % [
		ship_name,
		_state.credits,
		_state.used_cargo(),
		_state.cargo_capacity(),
		_state.recruited_wingmates.size(),
	]
	_quest_label.text = "当前任务: %s" % _state.active_quest_summary()


func _on_nearest_interactable_changed(target: StationInteractable) -> void:
	if _prompt_panel == null or _prompt_label == null:
		return
	if target == null or PlayerInputService.has_open_modal():
		_prompt_panel.visible = false
		return
	_prompt_label.text = "按 [F] %s · %s" % [target.display_name, target.action_prompt]
	_prompt_panel.visible = true


func _open_modal(panel: Control, modal_id: StringName) -> void:
	var prev_id := _active_modal_id
	if _active_modal != null and is_instance_valid(_active_modal):
		_active_modal.queue_free()
	_active_modal = panel
	_active_modal_id = modal_id
	# 先压入新模态再弹出旧模态，避免切换弹窗时状态机瞬间闪回 STATION_WALK。
	PlayerInputService.push_modal(modal_id)
	if prev_id != &"" and prev_id != modal_id:
		PlayerInputService.pop_modal(prev_id)
	_modal_root.add_child(_active_modal)
	_active_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _prompt_panel != null:
		_prompt_panel.visible = false


func _show_toast(msg: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_time = 3.2


func _open_trade_panel() -> void:
	var panel := TradePanel.new()
	panel.setup(_state, &"qiming_station")
	panel.closed.connect(close_active_modal)
	panel.transaction_completed.connect(func(msg: String) -> void:
		_refresh_hud()
		_show_toast(msg)
	)
	_open_modal(panel, &"trade")


func _open_refit_panel() -> void:
	var panel := RefitPanel.new()
	panel.setup(_state)
	panel.closed.connect(close_active_modal)
	panel.refit_changed.connect(func(msg: String) -> void:
		_refresh_ship_pad_preview()
		_refresh_hud()
		_show_toast(msg)
	)
	_open_modal(panel, &"refit")


func _open_lingyin_dialogue() -> void:
	var dlg := DialoguePanel.new()
	dlg.setup(
		"铃音",
		"启明港机库 · 首席改装娘",
		"得意 · 满手油污",
		Color(1.0, 0.76, 0.35, 1.0),
		Color(1.0, 0.92, 0.82, 1.0),
		"拿大厂 N+1 赔偿金买二手苍隼？眼光还挺务实嘛。要给四槽赋能升级、还是全款提一艘星穹巡洋舰，我都包拆包装——前提是别拿重型轨道炮往战机轻型槽里硬塞。",
		[
			{"text": "打开机库改装与维修面板", "callback": Callable(self, "_open_refit_panel")},
			{"text": "聊聊硬点规格规则", "callback": Callable(self, "_on_lingyin_tip")},
			{"text": "先逛逛再说", "callback": Callable(self, "close_active_modal")},
		]
	)
	_open_modal(dlg, &"dialogue")


func _on_lingyin_tip() -> void:
	_show_toast("铃音：战机吃轻/中型，巡洋舰吃中/重型，不匹配硬点会直接拒装！")
	close_active_modal()


func _open_xingjian_dialogue() -> void:
	var q := _state.quest_for(&"quest_startup_cells")
	var body := ""
	var choices: Array[Dictionary] = []
	if q.status == RpgQuestState.Status.AVAILABLE:
		body = "嘘——别看我黑眼圈重，我们的「星见动力」就差最后一步闭环了！风投嫌我没实物，能不能帮我从【赤铁矿带】拉 4 组「廉价聚变电池」回来？运费现结 950 信用点，再白送你一张天使轮原始股凭证！"
		choices.append({
			"text": "接下委托：去赤铁矿带采购 4 组聚变电池",
			"callback": Callable(self, "_on_accept_cells_quest"),
		})
	elif q.status == RpgQuestState.Status.ACTIVE:
		body = "赤铁矿带就在星图隔壁，那边的聚变电池便宜得像清仓甩卖。你货舱现在有 %d / %d 组，拉齐 4 组直接来中庭找我！" % [q.progress, q.target]
	elif q.status == RpgQuestState.Status.READY_TO_TURN_IN:
		body = "卧槽你真的拉回来了！太稳了！950 信用点马上打款，这张手写「星见动力原始股凭证」你一定收好——等下一阶段上市敲钟，咱俩直接财务自由！"
		choices.append({
			"text": "交付 4 组聚变电池（领 950 信用点 + 原始股凭证）",
			"callback": Callable(self, "_on_turn_in_cells_quest"),
		})
	else:
		body = "原型机已经在冒蓝烟……我是说进入热测试阶段了！等星网股交所开放，一定请你当第一位天使投资人！"
	choices.append({"text": "回头再聊", "callback": Callable(self, "close_active_modal")})
	var dlg := DialoguePanel.new()
	dlg.setup(
		"星见",
		"星见动力 · 种子轮创始人",
		"熬夜赶 PPT 中",
		Color(0.68, 0.84, 1.0, 1.0),
		Color(0.88, 0.94, 1.0, 1.0),
		body,
		choices
	)
	_open_modal(dlg, &"dialogue")


func _on_accept_cells_quest() -> void:
	_state.accept_quest(&"quest_startup_cells")
	_show_toast("已接取任务：星见的种子轮电池（需 4 组聚变电池）")
	close_active_modal()


func _on_turn_in_cells_quest() -> void:
	var res := _state.turn_in_quest(&"quest_startup_cells")
	if bool(res.get("ok", false)):
		_show_toast("任务完成！获得 %d 信用点与「星见动力」原始股凭证" % int(res["reward"]))
	else:
		_show_toast(String(res.get("reason", "交付失败")))
	close_active_modal()


func _open_ajiu_dialogue() -> void:
	var q := _state.quest_for(&"quest_rim_pirates")
	var body := ""
	var choices: Array[Dictionary] = []
	if q.status == RpgQuestState.Status.AVAILABLE:
		body = "最近【碎星边缘】那帮海盗嚣张得很，连我进货的合成奶茶原浆都敢截。替港务局和酒馆去碎星边缘清掉 3 艘海盗舰，回来我给你结 1,400 信用点——顺便建议拉上旁边白露一起飞。"
		choices.append({
			"text": "接下赏金单：前往碎星边缘击毁 3 艘海盗",
			"callback": Callable(self, "_on_accept_pirate_quest"),
		})
	elif q.status == RpgQuestState.Status.ACTIVE:
		body = "进度我看后台雷达记着呢：当前已击毁 %d / %d 艘碎星海盗。打完 3 艘直接回酒馆找我领赏金。" % [q.progress, q.target]
	elif q.status == RpgQuestState.Status.READY_TO_TURN_IN:
		body = "干得漂亮！碎星边缘那几个抢奶茶的终于安静了。1,400 信用点已经到账，以后有大活还找你。"
		choices.append({
			"text": "领取 1,400 信用点赏金",
			"callback": Callable(self, "_on_turn_in_pirate_quest"),
		})
	else:
		body = "碎星边缘刚清完一轮，现在正好适合买一船合成奶茶原浆倒去黑市赚差价。"
	choices.append({"text": "先去喝一杯", "callback": Callable(self, "close_active_modal")})
	var dlg := DialoguePanel.new()
	dlg.setup(
		"阿九",
		"霓虹酒馆 · 悬赏与情报贩子",
		"微笑算账",
		Color(1.0, 0.54, 0.62, 1.0),
		Color(1.0, 0.86, 0.88, 1.0),
		body,
		choices
	)
	_open_modal(dlg, &"dialogue")


func _on_accept_pirate_quest() -> void:
	_state.accept_quest(&"quest_rim_pirates")
	_show_toast("已接取赏金任务：清理碎星边缘劫掠者 (0/3)")
	close_active_modal()


func _on_turn_in_pirate_quest() -> void:
	var res := _state.turn_in_quest(&"quest_rim_pirates")
	if bool(res.get("ok", false)):
		_show_toast("赏金结清！获得 %d 信用点" % int(res["reward"]))
	close_active_modal()


func _open_bailu_dialogue() -> void:
	var recruited := _state.is_wingmate_recruited(&"bailu")
	var body := ""
	var choices: Array[Dictionary] = []
	if not recruited:
		body = "前星际大厂首席试飞员，上个月被「结构性毕业」了。现在还背着 28 年船贷……只要 300 信用点签约金，我就开自己的战机给你当护航僚机，出港全程编队跟你进退，绝不划水。"
		choices.append({
			"text": "支付 300 信用点，招募白露加入编队",
			"callback": Callable(self, "_on_recruit_bailu"),
		})
	else:
		body = "合同生效中！放心登舰出港吧，我会在护航弧线上帮你盯着侧面冷枪——前提是别把船开进陨石堆里。"
	choices.append({"text": "待会儿出港见", "callback": Callable(self, "close_active_modal")})
	var dlg := DialoguePanel.new()
	dlg.setup(
		"白露",
		"前大厂王牌试飞员 · 负债僚机",
		"职业假笑",
		Color(0.55, 0.92, 1.0, 1.0),
		Color(0.82, 0.96, 1.0, 1.0),
		body,
		choices
	)
	_open_modal(dlg, &"dialogue")


func _on_recruit_bailu() -> void:
	var res := _state.recruit_wingmate(&"bailu")
	if bool(res.get("ok", false)):
		_show_toast("白露已加入编队！出港后将以 AI 护航跟随你作战")
	else:
		_show_toast(String(res.get("reason", "招募失败")))
	close_active_modal()


func _open_news_board() -> void:
	var overlay := ColorRect.new()
	overlay.color = Color(0.01, 0.02, 0.05, 0.72)

	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(960.0, 620.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.07, 0.14, 0.96)
	style.border_color = Color(0.75, 0.52, 1.0, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "星网资讯大屏 · 三重力井行情参考（Phase 2 星网入口预留）"
	title.add_theme_font_override("font", UI_FONT)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.84, 0.68, 1.0, 1.0))
	vbox.add_child(title)

	var price_summary := Label.new()
	var lines: PackedStringArray = ["【三站实时参考买入价】"]
	for cid in [&"red_iron_ore", &"fusion_cell", &"compute_chip", &"synth_milk_tea"]:
		var def := _state.commodities[cid] as CommodityDef
		var p_qm := _state.market_for(&"qiming_station").buy_price(cid)
		var p_ir := _state.market_for(&"red_iron_station").buy_price(cid)
		var p_rm := _state.market_for(&"shattered_outpost").buy_price(cid)
		lines.append("  %-10s  启明港: %4d  |  赤铁矿带: %4d  |  碎星黑市: %4d" % [def.display_name, p_qm, p_ir, p_rm])
	price_summary.text = "\n".join(lines)
	price_summary.add_theme_font_override("font", UI_FONT)
	price_summary.add_theme_font_size_override("font_size", 18)
	price_summary.add_theme_color_override("font_color", Color(0.78, 0.94, 0.98, 1.0))
	vbox.add_child(price_summary)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var news_scroll := ScrollContainer.new()
	news_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(news_scroll)

	var news_list := VBoxContainer.new()
	news_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	news_list.add_theme_constant_override("separation", 10)
	news_scroll.add_child(news_list)

	for item in _state.news_feed:
		var lbl := Label.new()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = "[%s] %s\n    %s" % [String(item["tag"]), String(item["title"]), String(item["detail"])]
		lbl.add_theme_font_override("font", UI_FONT)
		lbl.add_theme_font_size_override("font_size", 17)
		lbl.add_theme_color_override("font_color", Color(0.92, 0.92, 0.96, 1.0))
		news_list.add_child(lbl)

	var close_btn := Button.new()
	close_btn.text = "关闭资讯大屏 [Esc]"
	close_btn.custom_minimum_size = Vector2(0.0, 44.0)
	close_btn.add_theme_font_override("font", UI_FONT)
	close_btn.add_theme_font_size_override("font_size", 20)
	close_btn.pressed.connect(close_active_modal)
	vbox.add_child(close_btn)

	_open_modal(overlay, &"news_board")
