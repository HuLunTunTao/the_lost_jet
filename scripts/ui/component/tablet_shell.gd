class_name TabletShell
extends Control

## 平板的主题只在本节点下继承，避免改变飞行 HUD 和对话框。
const ORBIT := preload("res://resource/ui/tablet/orbit.tres")
const FOOTER := preload("res://resource/ui/tablet/footer.png")
const HORIZON := preload("res://resource/ui/tablet/horizon.png")
const PAPER := Color("#ffe9bb")
const MINT := Color("#92cbb0")
const AMBER := Color("#efbb69")
const MUTED := Color("#a2b9b8")
const GIRL_SHEET: Texture2D = preload("res://resource/sprite/rpg/station_girl_sheet.png")

signal jump_requested(target_well_id: StringName)
signal data_changed(message: String)
signal repaired
signal closed

var _previous_scale := -1.0
var _state: UniverseState
var _initial_app: StringName = &"profile"
var _can_jump: bool = false
var _station_id: StringName = &""
var _allow_trade: bool = false
var _allow_refit: bool = false
var _allow_repair: bool = false

var _subject := ""
var _ship_subject := ""
var _trip_subject := -1
var _active_app: StringName = &""
var _slot_keys: Array[Label] = []
var _app_order: Array[StringName] = []
var _dock_buttons: Dictionary = {}
var _active_app_node: Control = null

var _bezel_frame: PanelContainer
var _signal_label: Label
var _context_badge: Label
var _wallet_label: Label
var _repair_btn: Button
var _close_btn: Button
var _dock_box: VBoxContainer
var _content_host: VBoxContainer
var _shortcuts := HBoxContainer.new()
var _footer_hint: Label


func setup(state: UniverseState, options: Dictionary = {}) -> void:
	_state = state
	_initial_app = options.get("initial_app", state.last_tablet_app if state != null else &"profile")
	_can_jump = bool(options.get("can_jump", false))
	_station_id = options.get("station_id", &"")
	_allow_trade = bool(options.get("allow_trade", false)) and _station_id != &""
	_allow_refit = bool(options.get("allow_refit", false))
	_allow_repair = bool(options.get("allow_repair", false))


func _ready() -> void:
	_previous_scale = Engine.time_scale
	Engine.time_scale = 0.2
	_state.market_changed.connect(_refresh_chrome)
	_state.market_changed.connect(_sync_apps, CONNECT_DEFERRED)
	theme = ORBIT
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if PlayerInputService != null and not PlayerInputService.input_device_changed.is_connected(_on_input_device_changed):
		PlayerInputService.input_device_changed.connect(_on_input_device_changed)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.008, 0.014, 0.032, 0.76)
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 硬件平板圆角金属玻璃外框（严格占视口 85%×85% 并居中）
	_bezel_frame = PanelContainer.new()
	_bezel_frame.name = "TabletBezel"
	var bezel_style := StyleBoxFlat.new()
	bezel_style.bg_color = Color("#192b31")
	bezel_style.border_color = Color("#496163")
	bezel_style.set_border_width_all(3)
	bezel_style.set_corner_radius_all(22)
	bezel_style.set_content_margin_all(14)
	_bezel_frame.add_theme_stylebox_override("panel", bezel_style)
	add_child(_bezel_frame)
	_bezel_frame.anchor_left = 0.075
	_bezel_frame.anchor_right = 0.925
	_bezel_frame.anchor_top = 0.075
	_bezel_frame.anchor_bottom = 0.925
	_bezel_frame.offset_left = 0.0
	_bezel_frame.offset_right = 0.0
	_bezel_frame.offset_top = 0.0
	_bezel_frame.offset_bottom = 0.0

	# 内屏 OS 玻璃面
	var screen_panel := PanelContainer.new()
	screen_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var screen_style := StyleBoxFlat.new()
	screen_style.bg_color = Color("#0a141c")
	screen_style.border_color = Color("#070d10")
	screen_style.set_border_width_all(1)
	screen_style.set_corner_radius_all(14)
	screen_style.set_content_margin_all(0)
	screen_panel.add_theme_stylebox_override("panel", screen_style)
	_bezel_frame.add_child(screen_panel)

	var os_vbox := VBoxContainer.new()
	os_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	os_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	os_vbox.add_theme_constant_override("separation", 0)
	screen_panel.add_child(os_vbox)

	_build_status_bar(os_vbox)
	_build_main_workspace(os_vbox)
	_build_bottom_bar(os_vbox)

	_build_dock_apps()
	var start_app := _initial_app if _app_order.has(_initial_app) else _app_order[0]
	select_app(start_app)
	_refresh_chrome()


func restore_time() -> void:
	if _previous_scale >= 0.0:
		Engine.time_scale = _previous_scale
		_previous_scale = -1.0


func _exit_tree() -> void:
	restore_time()
	if PlayerInputService != null and PlayerInputService.input_device_changed.is_connected(_on_input_device_changed):
		PlayerInputService.input_device_changed.disconnect(_on_input_device_changed)


func _input(event: InputEvent) -> void:
	if PlayerInputService == null or not is_visible_in_tree():
		return
	# 输入股票代码或实体名称时，Q/E 属于搜索框。
	if event is InputEventKey and get_viewport().gui_get_focus_owner() is LineEdit:
		return
	if PlayerInputService.is_event_action(event, &"tab_prev"):
		_mark_handled()
		_cycle_app(-1)
	elif PlayerInputService.is_event_action(event, &"tab_next"):
		_mark_handled()
		_cycle_app(1)


func active_app_id() -> StringName:
	return _active_app


func get_active_app_node() -> Control:
	return _active_app_node


func get_tablet_frame_rect() -> Rect2:
	return _bezel_frame.get_global_rect() if is_instance_valid(_bezel_frame) else Rect2()


func select_app(app_id: StringName) -> void:
	if not _app_order.has(app_id):
		return
	_slot_keys.clear()
	_active_app = app_id
	if _state != null and app_id in [&"home", &"contacts", &"enterprise", &"starmap", &"profile", &"finance", &"social"]:
		_state.last_tablet_app = app_id
	for child in _content_host.get_children():
		_content_host.remove_child(child)
		child.queue_free()
	_active_app_node = _create_app_view(app_id)
	if _active_app_node != null:
		_content_host.add_child(_active_app_node)
		_active_app_node.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if app_id in [&"profile", &"trade"]:
			var art := TextureRect.new()
			art.texture = FOOTER
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.custom_minimum_size.y = 154
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_content_host.add_child(art)
	_refresh_dock_styles()
	_refresh_chrome()


func _cycle_app(step: int) -> void:
	if _app_order.size() <= 1:
		return
	var idx := _app_order.find(_active_app)
	if idx < 0:
		idx = 0
	var next_idx := (idx + step + _app_order.size()) % _app_order.size()
	select_app(_app_order[next_idx])


func _build_status_bar(parent: VBoxContainer) -> void:
	var bar := PanelContainer.new()
	bar.custom_minimum_size = Vector2(0.0, 70.0)
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color("#070d10")
	bstyle.border_color = Color("#28414a")
	bstyle.border_width_bottom = 1
	bstyle.corner_radius_top_left = 14
	bstyle.corner_radius_top_right = 14
	bstyle.set_content_margin_all(14)
	bar.add_theme_stylebox_override("panel", bstyle)
	parent.add_child(bar)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 22)
	bar.add_child(hbox)

	var sun := Panel.new()
	sun.custom_minimum_size = Vector2(26, 26)
	sun.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var disc := StyleBoxFlat.new()
	disc.bg_color = Color("#ef4027")
	disc.set_corner_radius_all(13)
	sun.add_theme_stylebox_override("panel", disc)
	hbox.add_child(sun)
	hbox.add_child(_label("时间减速 · 0.2×", AMBER, 22))

	_signal_label = _label("", MUTED, 20)
	hbox.add_child(_signal_label)
	_context_badge = _label("", MINT, 20)
	_context_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_context_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hbox.add_child(_context_badge)
	_wallet_label = _label("", AMBER, 20)
	hbox.add_child(_wallet_label)

	if _allow_repair:
		_repair_btn = Button.new()
		_repair_btn.pressed.connect(_on_quick_repair_pressed)
		hbox.add_child(_repair_btn)

	_close_btn = Button.new()
	_close_btn.custom_minimum_size = Vector2(148.0, 34.0)
	_close_btn.pressed.connect(func() -> void: closed.emit())
	hbox.add_child(_close_btn)


func _build_main_workspace(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	parent.add_child(body)

	var dock_panel := PanelContainer.new()
	dock_panel.custom_minimum_size = Vector2(292.0, 0.0)
	var dstyle := StyleBoxFlat.new()
	dstyle.bg_color = Color("#070d10")
	dstyle.border_color = Color("#28414a")
	dstyle.border_width_right = 1
	dstyle.set_content_margin_all(0)
	dock_panel.add_theme_stylebox_override("panel", dstyle)
	body.add_child(dock_panel)

	_dock_box = VBoxContainer.new()
	_dock_box.add_theme_constant_override("separation", 10)
	var rail := VBoxContainer.new()
	rail.add_theme_constant_override("separation", 0)
	dock_panel.add_child(rail)
	var inset := MarginContainer.new()
	for edge in ["left", "right", "top"]:
		inset.add_theme_constant_override("margin_" + edge, 20)
	rail.add_child(inset)
	inset.add_child(_dock_box)

	# 固定画幅，避免应用数变化时裁掉彗星或拉伸地平线。
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail.add_child(spacer)
	var poster := TextureRect.new()
	poster.texture = HORIZON
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	poster.custom_minimum_size.y = 142
	poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(poster)

	var content_margin := MarginContainer.new()
	content_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_margin.add_theme_constant_override("margin_left", 20)
	content_margin.add_theme_constant_override("margin_right", 20)
	content_margin.add_theme_constant_override("margin_top", 16)
	content_margin.add_theme_constant_override("margin_bottom", 14)
	body.add_child(content_margin)

	_content_host = VBoxContainer.new()
	_content_host.add_theme_constant_override("separation", 16)
	_content_host.name = "TabletAppContent"
	_content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_margin.add_child(_content_host)


func _build_bottom_bar(parent: VBoxContainer) -> void:
	var footer := PanelContainer.new()
	footer.custom_minimum_size = Vector2(0.0, 48.0)
	var fstyle := StyleBoxFlat.new()
	fstyle.bg_color = Color("#070d10")
	fstyle.border_color = Color("#28414a")
	fstyle.border_width_top = 1
	fstyle.corner_radius_bottom_left = 14
	fstyle.corner_radius_bottom_right = 14
	fstyle.set_content_margin_all(8)
	footer.add_theme_stylebox_override("panel", fstyle)
	parent.add_child(footer)

	_footer_hint = Label.new()
	_footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_hint.add_theme_color_override("font_color", MUTED)
	var strip := HBoxContainer.new()
	footer.add_child(strip)
	strip.add_child(_shortcuts)
	_footer_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_child(_footer_hint)

func _update_shortcuts() -> void:
	for child in _shortcuts.get_children():
		_shortcuts.remove_child(child)
		child.queue_free()
	for id in _state.pins:
		if not _dock_buttons.has(id):
			continue
		var btn := Button.new()
		btn.text = _dock_buttons[id].text
		btn.add_theme_font_size_override("font_size", 18)
		btn.pressed.connect(select_app.bind(id))
		_shortcuts.add_child(btn)


func _build_dock_apps() -> void:
	_app_order.clear()
	_dock_buttons.clear()
	for child in _dock_box.get_children():
		child.queue_free()

	_add_dock_section("随身应用")
	_add_dock_app(&"home", "主页", "全部应用与快捷入口")
	_add_dock_app(&"contacts", "联系人", "私信与合伙")
	if _state.enterprise.can_manage(_state):
		_add_dock_app(&"enterprise", "企业中心", "运营与人事")
	else:
		_state.pins.erase(&"enterprise")
	_add_dock_app(&"starmap", "星图跃迁" if _can_jump else "星域星图", "导航与重力井")
	_add_dock_app(&"profile", "个人状态", "座驾 · 货舱 · 任务")
	_add_dock_app(&"finance", "金融行情", "股交所 · 星查查 · 大宗行情通")
	_add_dock_app(&"social", "星际社交圈", "星网热搜 · 企业公告 · 热评")

	if _allow_trade or _allow_refit:
		_dock_box.add_child(HSeparator.new())
		_add_dock_section("站点服务")
		if _allow_trade:
			_add_dock_app(&"trade", "大宗交易所", "实时库存买卖")
		if _allow_refit:
			_add_dock_app(&"refit", "机库改装台", "四槽武器与换舰")


	_update_shortcuts()

func _add_dock_section(title: String) -> void:
	_dock_box.add_child(_label(title, MINT, 20))


func _add_dock_app(app_id: StringName, title: String, subtitle: String) -> void:
	_app_order.append(app_id)
	var btn := Button.new()
	btn.name = "DockBtn_%s" % String(app_id)
	btn.text = title
	btn.tooltip_text = subtitle
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size.y = 54
	btn.add_theme_font_size_override("font_size", 26)
	btn.pressed.connect(select_app.bind(app_id))
	_dock_box.add_child(btn)
	_dock_buttons[app_id] = btn


func _refresh_dock_styles() -> void:
	for app_id in _dock_buttons:
		var btn := _dock_buttons[app_id] as Button
		btn.theme_type_variation = &"Active" if app_id == _active_app else &"Dock"


func _refresh_chrome() -> void:
	if _state == null:
		return
	var well := _state.current_well()
	var well_name := well.display_name if well != null else "未知空域"
	_signal_label.text = "%s  /  实时在线" % well_name
	if _can_jump:
		_context_badge.text = "星门已连接"
	elif _allow_trade or _allow_refit:
		_context_badge.text = "%s · 已连接" % (well.station_name if well != null else "空间站")
	else:
		_context_badge.text = "自由航行"

	_wallet_label.text = "%d Cr    货舱 %d / %d" % [_state.credits, _state.used_cargo(), _state.cargo_capacity()]

	if is_instance_valid(_repair_btn):
		var cost := _state.repair_cost()
		_repair_btn.disabled = cost <= 0
		_repair_btn.text = "船体完好" if cost <= 0 else "快速维修 (%d)" % cost

	_close_btn.text = "收起平板 %s" % InputPrompt.bracket(&"cancel")
	_footer_hint.text = "%s   |   %s/%s 切换应用   |   %s / %s 收起平板" % [
		InputPrompt.device_display_name(),
		InputPrompt.bracket(&"tab_prev"),
		InputPrompt.bracket(&"tab_next"),
		InputPrompt.bracket(&"tablet"),
		InputPrompt.bracket(&"cancel"),
	]


func _sync_apps() -> void:
	if not is_inside_tree():
		return
	if _app_order.has(&"enterprise") != _state.enterprise.can_manage(_state):
		_build_dock_apps()
		if not _app_order.has(_active_app):
			select_app(&"home")
		_refresh_dock_styles()

func _go(app: StringName, subject: String = "", asset: String = "", trip: int = -1) -> void:
	_sync_apps()
	if app == &"eye":
		_on_finance_requested(subject, true)
		return
	_subject = subject
	_ship_subject = asset
	_trip_subject = trip
	select_app(app)
	_subject = ""
	_ship_subject = ""
	_trip_subject = -1

func _enterprise_panel(app: StringName) -> Control:
	var scene := preload("res://scene/ui/component/enterprise_panel.tscn")
	if app == &"home":
		scene = preload("res://scene/ui/component/tablet_home.tscn")
	elif app == &"register":
		scene = preload("res://scene/ui/component/enterprise_register.tscn")
	var panel = scene.instantiate()
	panel.state = _state
	panel.mode = str(app)
	panel.selected = _subject
	if app == &"enterprise" and not _ship_subject.is_empty():
		panel.section = 1
		panel.asset = _ship_subject
		panel.trip_target = _trip_subject
	panel.navigate.connect(_go)
	panel.pins_changed.connect(_update_shortcuts)
	panel.notice.connect(func(msg: String): data_changed.emit(msg))
	return panel

func _create_app_view(app_id: StringName) -> Control:
	match app_id:
		&"contacts", &"home", &"enterprise":
			return _enterprise_panel(app_id)
		&"starmap":
			var starmap := StarmapPanel.new()
			starmap.setup(_state, _can_jump, true)
			starmap.jump_requested.connect(func(wid: StringName) -> void: jump_requested.emit(wid))
			return starmap
		&"profile":
			return _build_profile_app()
		&"social":
			var social := preload("res://scene/ui/component/social_panel.tscn").instantiate() as SocialPanel
			social.state = _state
			social.finance_requested.connect(_on_finance_requested)
			return social
		&"finance":
			return _build_finance_app()
		&"trade":
			var trade := TradePanel.new()
			trade.setup(_state, _station_id, true)
			trade.transaction_completed.connect(func(msg: String) -> void:
				_refresh_chrome()
				data_changed.emit(msg)
			)
			return trade
		&"refit":
			var refit := RefitPanel.new()
			refit.setup(_state, true)
			refit.refit_changed.connect(func(msg: String) -> void:
				_refresh_chrome()
				data_changed.emit(msg)
			)
			return refit
		_:
			return _build_profile_app()


func _label(value: String, ink: Color = PAPER, pixels: int = 24) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", ink)
	label.add_theme_font_size_override("font_size", pixels)
	return label


func _paragraph(value: String, ink: Color = MUTED) -> Label:
	var label := _label(value, ink)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _section(parent: Container, title: String, expand: bool = false) -> VBoxContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand:
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	card.add_child(box)
	if not title.is_empty():
		box.add_child(_label(title, AMBER, 30))
	return box


func _row(parent: Container, title: String, value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	parent.add_child(row)
	var key := _label(title)
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(key)
	row.add_child(_label(value, MINT))
	return row


func _build_profile_app() -> Control:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 16)
	root.add_child(left)
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 20)
	_section(left, "").add_child(id_row)
	var atlas := AtlasTexture.new()
	atlas.atlas = GIRL_SHEET
	atlas.region = Rect2(0, 0, 48, 48)
	var avatar := TextureRect.new()
	avatar.texture = atlas
	avatar.custom_minimum_size = Vector2(120, 120)
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	id_row.add_child(avatar)
	var bio := VBoxContainer.new()
	bio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bio.add_theme_constant_override("separation", 10)
	id_row.add_child(bio)
	bio.add_child(_label("自由舰长", PAPER, 30))
	bio.add_child(_paragraph("从星际大厂毕业，用 N+1 赔偿金买下二手战机，闯荡深空。"))

	var ship := _section(left, "当前座驾", true)
	var loadout := _state.active_loadout()
	_row(ship, String(_state.active_ship_info().get("name", "未知")), "武器已展开" if _state.weapons_armed else "安全巡航")
	_row(ship, "舰体耐久", "%d / %d" % [_state.active_ship_hp, loadout.hp_max if loadout else 0])
	_row(ship, "护盾上限", "%.0f" % (loadout.shield_max if loadout else 0.0))
	_row(ship, "编队僚机", "小蓝 · 护航中" if _state.is_wingmate_recruited(&"bailu") else "暂无 · 可在启明港酒馆招募")
	ship.add_child(HSeparator.new())
	ship.add_child(_label("武器装配", AMBER, 30))
	for i in 4:
		var w: WeaponLoadout = loadout.weapons[i] if loadout != null and i < loadout.weapons.size() else null
		var name_text := "空槽"
		var ammo := ""
		if w != null:
			var saved := _state.active_ship_weapon_ammo[i] if i < _state.active_ship_weapon_ammo.size() else -1
			ammo = "%d / %d" % [w.max_ammo if saved < 0 else saved, w.max_ammo]
			name_text = "%s  ·  %s%s" % [w.display_name, RpgCatalog.size_label(w.size), RpgCatalog.kind_label(w.kind)]
		var row := _row(ship, name_text, ammo)
		var key := _label(InputPrompt.slot_label(i), AMBER)
		_slot_keys.append(key)
		key.custom_minimum_size.x = 32
		row.add_child(key)
		row.move_child(key, 0)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 16)
	root.add_child(right)
	var cargo := _section(right, "货舱    %d / %d" % [_state.used_cargo(), _state.cargo_capacity()])
	if _state.used_cargo() == 0:
		cargo.add_child(_paragraph("货舱空空如也，去赤铁矿带或启明港倒点货吧。"))
	for cid in _state.cargo:
		var qty := int(_state.cargo[cid])
		if qty > 0:
			var def := _state.commodities.get(cid) as CommodityDef
			_row(cargo, def.display_name if def else String(cid), "× %d" % qty)
	if bool(_state.story_flags.get("xingjian_angel_voucher", false)):
		cargo.add_child(_paragraph("凭证 · 星见动力天使轮原始股手写凭证", MINT))
	var quests := _section(right, "任务日志", true)
	for qid in [&"quest_startup_cells", &"quest_rim_pirates"]:
		var q := _state.quest_for(qid)
		if q != null:
			_row(quests, q.title, q.status_label())
			quests.add_child(_paragraph(q.description))
	return root


func _on_finance_requested(company: StringName, show_graph: bool) -> void:
	_state.net_tab = 1 if show_graph else 0
	select_app(&"finance")
	var panel := _active_app_node as SpaceNetPanel
	if show_graph:
		panel.select_company(company)
	else:
		panel.select_stock(company)


func _build_finance_app() -> Control:
	var panel := preload("res://scene/ui/component/space_net_panel.tscn").instantiate() as SpaceNetPanel
	panel.state = _state
	var portal := Button.new()
	portal.name = "Companies"
	portal.text = "注册企业 · 非上市权益"
	portal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portal.pressed.connect(_open_registration)
	panel.get_node("Tabs").add_child(portal)
	panel.changed.connect(func(msg: String) -> void:
		_refresh_chrome()
		data_changed.emit(msg)
	)
	return panel


func _on_quick_repair_pressed() -> void:
	var res := _state.repair_active_ship()
	if bool(res.get("ok", false)):
		repaired.emit()
		data_changed.emit("船体已修复并补满弹药，花费 %d 信用点" % int(res["spent"]))
	else:
		data_changed.emit(String(res.get("reason", "无需维修")))
	_refresh_chrome()
	if _active_app == &"profile":
		select_app(_active_app)
	elif _active_app_node is SpaceNetPanel or _active_app_node is TradePanel:
		_active_app_node.call("refresh")


func _on_input_device_changed(_device: InputPrompt.Device, _style: InputPrompt.JoyStyle) -> void:
	# 只就地刷新状态栏与提示文案，绝不在鼠标按下瞬间销毁并重建当前应用内的按钮。
	_refresh_chrome()
	for i in _slot_keys.size():
		_slot_keys[i].text = InputPrompt.slot_label(i)
	if _active_app_node != null and _active_app_node.has_method("refresh_prompt_labels"):
		_active_app_node.call("refresh_prompt_labels")


func _mark_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

func _open_registration() -> void:
	for child in _content_host.get_children():
		_content_host.remove_child(child)
		child.queue_free()
	_active_app_node = _enterprise_panel(&"register")
	_content_host.add_child(_active_app_node)
