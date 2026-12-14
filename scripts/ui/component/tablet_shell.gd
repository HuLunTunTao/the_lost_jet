class_name TabletShell
extends Control

## 现代 OS 风格星舰随身平板（StarOS）：
## 统一承载星图、个人状态、金融行情及站点服务（交易/机库改装）等全部非对话 UI。
## 在星门准备跃迁时本质也是拉起平板并切至「星图」应用，仅额外解锁跃迁操作链路。

const UI_FONT: Font = preload("res://resource/font/fusion-pixel-10px-monospaced-zh_hans.ttf")
const GIRL_SHEET: Texture2D = preload("res://resource/sprite/rpg/station_girl_sheet.png")

signal jump_requested(target_well_id: StringName)
signal data_changed(message: String)
signal repaired
signal closed

var _state: UniverseState
var _initial_app: StringName = &"profile"
var _can_jump: bool = false
var _station_id: StringName = &""
var _allow_trade: bool = false
var _allow_refit: bool = false
var _allow_repair: bool = false

var _active_app: StringName = &""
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
var _content_host: Control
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
	bezel_style.bg_color = Color(0.055, 0.075, 0.115, 0.98)
	bezel_style.border_color = Color(0.36, 0.74, 0.96, 0.85)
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
	screen_style.bg_color = Color(0.025, 0.042, 0.082, 0.99)
	screen_style.border_color = Color(0.2, 0.34, 0.52, 0.65)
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


func _exit_tree() -> void:
	if PlayerInputService != null and PlayerInputService.input_device_changed.is_connected(_on_input_device_changed):
		PlayerInputService.input_device_changed.disconnect(_on_input_device_changed)


func _input(event: InputEvent) -> void:
	if PlayerInputService == null or not is_visible_in_tree():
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
	_active_app = app_id
	if _state != null and app_id in [&"starmap", &"profile", &"finance"]:
		_state.last_tablet_app = app_id
	for child in _content_host.get_children():
		_content_host.remove_child(child)
		child.queue_free()
	_active_app_node = _create_app_view(app_id)
	if _active_app_node != null:
		_content_host.add_child(_active_app_node)
		_active_app_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	bar.custom_minimum_size = Vector2(0.0, 52.0)
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.04, 0.072, 0.132, 1.0)
	bstyle.border_color = Color(0.22, 0.42, 0.64, 0.65)
	bstyle.border_width_bottom = 1
	bstyle.corner_radius_top_left = 14
	bstyle.corner_radius_top_right = 14
	bstyle.set_content_margin_all(10)
	bar.add_theme_stylebox_override("panel", bstyle)
	parent.add_child(bar)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 14)
	bar.add_child(hbox)

	var brand := Label.new()
	brand.text = "StarOS 4.7"
	brand.add_theme_font_override("font", UI_FONT)
	brand.add_theme_font_size_override("font_size", 20)
	brand.add_theme_color_override("font_color", Color(0.42, 0.92, 1.0, 1.0))
	hbox.add_child(brand)

	_signal_label = Label.new()
	_signal_label.add_theme_font_override("font", UI_FONT)
	_signal_label.add_theme_font_size_override("font_size", 16)
	_signal_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.96, 1.0))
	hbox.add_child(_signal_label)

	_context_badge = Label.new()
	_context_badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_context_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_badge.add_theme_font_override("font", UI_FONT)
	_context_badge.add_theme_font_size_override("font_size", 17)
	hbox.add_child(_context_badge)

	_wallet_label = Label.new()
	_wallet_label.add_theme_font_override("font", UI_FONT)
	_wallet_label.add_theme_font_size_override("font_size", 18)
	_wallet_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48, 1.0))
	hbox.add_child(_wallet_label)

	if _allow_repair:
		_repair_btn = Button.new()
		_repair_btn.add_theme_font_override("font", UI_FONT)
		_repair_btn.add_theme_font_size_override("font_size", 16)
		_repair_btn.pressed.connect(_on_quick_repair_pressed)
		hbox.add_child(_repair_btn)

	_close_btn = Button.new()
	_close_btn.custom_minimum_size = Vector2(138.0, 34.0)
	_close_btn.add_theme_font_override("font", UI_FONT)
	_close_btn.add_theme_font_size_override("font_size", 16)
	_close_btn.pressed.connect(func() -> void: closed.emit())
	hbox.add_child(_close_btn)


func _build_main_workspace(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	parent.add_child(body)

	var dock_panel := PanelContainer.new()
	dock_panel.custom_minimum_size = Vector2(256.0, 0.0)
	var dstyle := StyleBoxFlat.new()
	dstyle.bg_color = Color(0.032, 0.056, 0.105, 1.0)
	dstyle.border_color = Color(0.2, 0.36, 0.56, 0.6)
	dstyle.border_width_right = 1
	dstyle.set_content_margin_all(14)
	dock_panel.add_theme_stylebox_override("panel", dstyle)
	body.add_child(dock_panel)

	_dock_box = VBoxContainer.new()
	_dock_box.add_theme_constant_override("separation", 10)
	dock_panel.add_child(_dock_box)

	var content_margin := MarginContainer.new()
	content_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_margin.add_theme_constant_override("margin_left", 20)
	content_margin.add_theme_constant_override("margin_right", 20)
	content_margin.add_theme_constant_override("margin_top", 16)
	content_margin.add_theme_constant_override("margin_bottom", 14)
	body.add_child(content_margin)

	_content_host = Control.new()
	_content_host.name = "TabletAppContent"
	_content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_margin.add_child(_content_host)


func _build_bottom_bar(parent: VBoxContainer) -> void:
	var footer := PanelContainer.new()
	footer.custom_minimum_size = Vector2(0.0, 38.0)
	var fstyle := StyleBoxFlat.new()
	fstyle.bg_color = Color(0.03, 0.052, 0.098, 1.0)
	fstyle.border_color = Color(0.2, 0.36, 0.56, 0.55)
	fstyle.border_width_top = 1
	fstyle.corner_radius_bottom_left = 14
	fstyle.corner_radius_bottom_right = 14
	fstyle.set_content_margin_all(8)
	footer.add_theme_stylebox_override("panel", fstyle)
	parent.add_child(footer)

	_footer_hint = Label.new()
	_footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_hint.add_theme_font_override("font", UI_FONT)
	_footer_hint.add_theme_font_size_override("font_size", 15)
	_footer_hint.add_theme_color_override("font_color", Color(0.66, 0.8, 0.92, 1.0))
	footer.add_child(_footer_hint)


func _build_dock_apps() -> void:
	_app_order.clear()
	_dock_buttons.clear()
	for child in _dock_box.get_children():
		child.queue_free()

	_add_dock_section("随身系统应用")
	_add_dock_app(&"starmap", "星图跃迁" if _can_jump else "星域星图", "导航与重力井")
	_add_dock_app(&"profile", "个人状态", "座驾 · 货舱 · 任务")
	_add_dock_app(&"finance", "金融行情", "物价 · 快讯 · 股交所")

	if _allow_trade or _allow_refit:
		_dock_box.add_child(HSeparator.new())
		_add_dock_section("已接入站点服务")
		if _allow_trade:
			_add_dock_app(&"trade", "大宗交易所", "实时库存买卖")
		if _allow_refit:
			_add_dock_app(&"refit", "机库改装台", "四槽武器与换舰")


func _add_dock_section(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_override("font", UI_FONT)
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.55, 0.7, 0.85, 1.0))
	_dock_box.add_child(lbl)


func _add_dock_app(app_id: StringName, title: String, subtitle: String) -> void:
	_app_order.append(app_id)
	var btn := Button.new()
	btn.name = "DockBtn_%s" % String(app_id)
	btn.text = "%s\n%s" % [title, subtitle]
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(0.0, 62.0)
	btn.add_theme_font_override("font", UI_FONT)
	btn.add_theme_font_size_override("font_size", 16)
	btn.pressed.connect(select_app.bind(app_id))
	_dock_box.add_child(btn)
	_dock_buttons[app_id] = btn


func _refresh_dock_styles() -> void:
	for app_id in _dock_buttons:
		var btn := _dock_buttons[app_id] as Button
		if btn == null:
			continue
		var selected: bool = app_id == _active_app
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.11, 0.24, 0.4, 0.96) if selected else Color(0.05, 0.09, 0.16, 0.85)
		style.border_color = Color(0.42, 0.92, 1.0, 0.95) if selected else Color(0.2, 0.34, 0.5, 0.45)
		style.border_width_left = 4 if selected else 1
		style.border_width_top = 1
		style.border_width_right = 1
		style.border_width_bottom = 1
		style.set_corner_radius_all(8)
		style.set_content_margin_all(10)
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", style)
		btn.add_theme_stylebox_override("pressed", style)
		btn.add_theme_color_override("font_color", Color(0.95, 0.99, 1.0, 1.0) if selected else Color(0.75, 0.84, 0.92, 1.0))


func _refresh_chrome() -> void:
	if _state == null:
		return
	var well := _state.current_well()
	var well_name := well.display_name if well != null else "未知空域"
	var signal_text := "5G-Q 满格"
	if well != null:
		if well.danger_level == 1:
			signal_text = "中继 3 格"
		elif well.danger_level >= 2:
			signal_text = "边疆缓存"
	_signal_label.text = "%s · %s · %s" % [well_name, signal_text, InputPrompt.device_display_name()]

	if _can_jump:
		_context_badge.text = "星门跃迁链路已连接 · 可直接在星图发起跃迁"
		_context_badge.add_theme_color_override("font_color", Color(0.45, 0.98, 0.72, 1.0))
	elif _allow_trade or _allow_refit:
		var station_label := well.station_name if well != null else "空间站"
		_context_badge.text = "已接入「%s」局域服务" % station_label
		_context_badge.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0, 1.0))
	else:
		_context_badge.text = "离线便携模式 · 随时查阅状态、星图与行情"
		_context_badge.add_theme_color_override("font_color", Color(0.78, 0.86, 0.95, 1.0))

	_wallet_label.text = "信用点: %d  |  货舱: %d/%d" % [_state.credits, _state.used_cargo(), _state.cargo_capacity()]

	if is_instance_valid(_repair_btn):
		var cost := _state.repair_cost()
		_repair_btn.disabled = cost <= 0
		_repair_btn.text = "船体完好" if cost <= 0 else "快速维修 (%d)" % cost

	_close_btn.text = "收起平板 %s" % InputPrompt.bracket(&"cancel")
	_footer_hint.text = "当前设备: %s   |   %s/%s 切换应用   |   %s / %s 收起平板" % [
		InputPrompt.device_display_name(),
		InputPrompt.bracket(&"tab_prev"),
		InputPrompt.bracket(&"tab_next"),
		InputPrompt.bracket(&"tablet"),
		InputPrompt.bracket(&"cancel"),
	]


func _create_app_view(app_id: StringName) -> Control:
	match app_id:
		&"starmap":
			var starmap := StarmapPanel.new()
			starmap.setup(_state, _can_jump, true)
			starmap.jump_requested.connect(func(wid: StringName) -> void: jump_requested.emit(wid))
			return starmap
		&"profile":
			return _build_profile_app()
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


func _build_profile_app() -> Control:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 18)

	# 左栏：舰长档案 + 座驾与武器状态
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(460.0, 0.0)
	left.add_theme_constant_override("separation", 14)
	root.add_child(left)

	var id_card := _make_card(Color(0.32, 0.8, 0.98, 0.7))
	left.add_child(id_card)
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 16)
	id_card.add_child(id_row)

	var atlas := AtlasTexture.new()
	atlas.atlas = GIRL_SHEET
	atlas.region = Rect2(0.0, 0.0, 48.0, 48.0)
	var avatar := TextureRect.new()
	avatar.texture = atlas
	avatar.custom_minimum_size = Vector2(96.0, 96.0)
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	id_row.add_child(avatar)

	var bio := Label.new()
	bio.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bio.text = "自由舰长 · 独立个体户\n前星际大厂毕业生，持 N+1 赔偿金购入二手战机闯荡深空。\n武器保险状态：%s" % ("已展开" if _state.weapons_armed else "已收起（安全巡航）")
	bio.add_theme_font_override("font", UI_FONT)
	bio.add_theme_font_size_override("font_size", 17)
	bio.add_theme_color_override("font_color", Color(0.9, 0.96, 1.0, 1.0))
	id_row.add_child(bio)

	var ship_card := _make_card(Color(1.0, 0.78, 0.38, 0.65))
	ship_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(ship_card)
	var ship_info := _state.active_ship_info()
	var loadout := _state.active_loadout()
	var lines: PackedStringArray = [
		"【当前座驾与武器配置】",
		"舰体：%s" % String(ship_info.get("name", "未知")),
		"耐久：%d / %d   |   护盾：%.0f" % [_state.active_ship_hp, loadout.hp_max if loadout else 0, loadout.shield_max if loadout else 0.0],
		"编队僚机：%s" % ("白露（护航中）" if _state.is_wingmate_recruited(&"bailu") else "暂无（可前往启明港酒馆招募）"),
		"",
		"四槽装配（按当前 %s 提示）：" % InputPrompt.device_display_name(),
	]
	for i in 4:
		var w: WeaponLoadout = loadout.weapons[i] if loadout != null and i < loadout.weapons.size() else null
		var ammo_note := ""
		if w != null:
			var saved_a := _state.active_ship_weapon_ammo[i] if i < _state.active_ship_weapon_ammo.size() else -1
			var cur_a := w.max_ammo if saved_a < 0 else saved_a
			ammo_note = "（弹药 %d/%d）" % [cur_a, w.max_ammo]
		var wtext := "空槽" if w == null else "%s [%s·%s]%s" % [w.display_name, RpgCatalog.size_label(w.size), RpgCatalog.kind_label(w.kind), ammo_note]
		lines.append("  [%s] %s" % [InputPrompt.slot_label(i), wtext])
	var ship_lbl := Label.new()
	ship_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ship_lbl.text = "\n".join(lines)
	ship_lbl.add_theme_font_override("font", UI_FONT)
	ship_lbl.add_theme_font_size_override("font_size", 17)
	ship_card.add_child(ship_lbl)

	# 右栏：货舱明细 + 任务追踪与凭证
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 14)
	root.add_child(right)

	var cargo_card := _make_card(Color(0.42, 0.94, 0.74, 0.65))
	cargo_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(cargo_card)
	var cargo_lines: PackedStringArray = ["【飞船货舱明细（%d / %d）】" % [_state.used_cargo(), _state.cargo_capacity()]]
	if _state.cargo.is_empty():
		cargo_lines.append("  货舱空空如也，去赤铁矿带或启明港倒点货吧。")
	else:
		for cid in _state.cargo:
			var qty := int(_state.cargo[cid])
			if qty <= 0:
				continue
			var def := _state.commodities.get(cid) as CommodityDef
			cargo_lines.append("  · %s × %d" % [def.display_name if def else String(cid), qty])
	if bool(_state.story_flags.get("xingjian_angel_voucher", false)):
		cargo_lines.append("")
		cargo_lines.append("【个人关键凭证】")
		cargo_lines.append("  ★ 「星见动力」天使轮原始股手写凭证（Phase 2 股权穿透可兑现）")
	var cargo_lbl := Label.new()
	cargo_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cargo_lbl.text = "\n".join(cargo_lines)
	cargo_lbl.add_theme_font_override("font", UI_FONT)
	cargo_lbl.add_theme_font_size_override("font_size", 17)
	cargo_card.add_child(cargo_lbl)

	var quest_card := _make_card(Color(0.84, 0.66, 1.0, 0.65))
	quest_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(quest_card)
	var q_lines: PackedStringArray = ["【任务日志】"]
	for qid in [&"quest_startup_cells", &"quest_rim_pirates"]:
		var q := _state.quest_for(qid)
		if q == null:
			continue
		q_lines.append("  · %s  [%s]" % [q.title, q.status_label()])
		q_lines.append("    %s" % q.description)
	var quest_lbl := Label.new()
	quest_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_lbl.text = "\n".join(q_lines)
	quest_lbl.add_theme_font_override("font", UI_FONT)
	quest_lbl.add_theme_font_size_override("font_size", 17)
	quest_card.add_child(quest_lbl)

	return root


func _build_finance_app() -> Control:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)

	# 顶部三资产卡片
	var kpi_row := HBoxContainer.new()
	kpi_row.add_theme_constant_override("separation", 14)
	root.add_child(kpi_row)

	var cargo_val := 0
	var ref_market := _state.market_for(&"qiming_station")
	for cid in _state.cargo:
		cargo_val += int(_state.cargo[cid]) * (ref_market.sell_price(cid) if ref_market else 0)

	kpi_row.add_child(_make_kpi_card("流动信用点", "%d Cr" % _state.credits, Color(1.0, 0.86, 0.45, 1.0)))
	kpi_row.add_child(_make_kpi_card("货舱参考估值", "%d Cr" % cargo_val, Color(0.45, 0.96, 0.78, 1.0)))
	var equity_text := "1 份原始股凭证" if bool(_state.story_flags.get("xingjian_angel_voucher", false)) else "0 份（未持股）"
	kpi_row.add_child(_make_kpi_card("一级市场股权", equity_text, Color(0.72, 0.84, 1.0, 1.0)))

	# 中部：三重力井行情比价表
	var market_card := _make_card(Color(0.32, 0.78, 0.96, 0.7))
	root.add_child(market_card)
	var lines: PackedStringArray = ["【三重力井大宗商品参考买入价（实时库存联动）】"]
	for cid in [&"red_iron_ore", &"fusion_cell", &"compute_chip", &"synth_milk_tea"]:
		var def := _state.commodities[cid] as CommodityDef
		var p_qm := _state.market_for(&"qiming_station").buy_price(cid)
		var p_ir := _state.market_for(&"red_iron_station").buy_price(cid)
		var p_rm := _state.market_for(&"shattered_outpost").buy_price(cid)
		lines.append("  %-10s   启明港: %4d   |   赤铁矿带: %4d   |   碎星黑市: %4d" % [def.display_name, p_qm, p_ir, p_rm])
	var market_lbl := Label.new()
	market_lbl.text = "\n".join(lines)
	market_lbl.add_theme_font_override("font", UI_FONT)
	market_lbl.add_theme_font_size_override("font_size", 18)
	market_lbl.add_theme_color_override("font_color", Color(0.84, 0.96, 1.0, 1.0))
	market_card.add_child(market_lbl)

	# 底部左右：星网财经快讯 + Phase 2 股交所/股权穿透预告卡
	var bottom_row := HBoxContainer.new()
	bottom_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_row.add_theme_constant_override("separation", 14)
	root.add_child(bottom_row)

	var news_card := _make_card(Color(0.75, 0.56, 1.0, 0.65))
	news_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(news_card)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	news_card.add_child(scroll)
	var nlist := VBoxContainer.new()
	nlist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nlist.add_theme_constant_override("separation", 8)
	scroll.add_child(nlist)
	var ntitle := Label.new()
	ntitle.text = "【星网商业快讯流】"
	ntitle.add_theme_font_override("font", UI_FONT)
	ntitle.add_theme_font_size_override("font_size", 18)
	ntitle.add_theme_color_override("font_color", Color(0.86, 0.7, 1.0, 1.0))
	nlist.add_child(ntitle)
	for item in _state.news_feed:
		var lbl := Label.new()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = "[%s] %s — %s" % [String(item["tag"]), String(item["title"]), String(item["detail"])]
		lbl.add_theme_font_override("font", UI_FONT)
		lbl.add_theme_font_size_override("font_size", 15)
		lbl.add_theme_color_override("font_color", Color(0.9, 0.92, 0.96, 1.0))
		nlist.add_child(lbl)

	var exchange_card := _make_card(Color(1.0, 0.68, 0.34, 0.65))
	exchange_card.custom_minimum_size = Vector2(360.0, 0.0)
	bottom_row.add_child(exchange_card)
	var ex_lbl := Label.new()
	ex_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ex_lbl.text = "【星际股交所 · 星查查】\n状态：Phase 2 接入中\n\n已登记站点实体：\n · qiming_commerce（启明商贸）\n · red_iron_mining（赤铁矿业）\n · shattered_freeport（碎星黑市）\n\n商队经济上线后，将在此开放股票做多/做空与公司股权穿透图。"
	ex_lbl.add_theme_font_override("font", UI_FONT)
	ex_lbl.add_theme_font_size_override("font_size", 16)
	ex_lbl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.78, 1.0))
	exchange_card.add_child(ex_lbl)

	return root


func _make_card(border_col: Color) -> PanelContainer:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.075, 0.14, 0.94)
	style.border_color = border_col
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	card.add_theme_stylebox_override("panel", style)
	return card


func _make_kpi_card(title: String, value: String, color: Color) -> PanelContainer:
	var card := _make_card(color)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	var t := Label.new()
	t.text = title
	t.add_theme_font_override("font", UI_FONT)
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9, 1.0))
	box.add_child(t)
	var v := Label.new()
	v.text = value
	v.add_theme_font_override("font", UI_FONT)
	v.add_theme_font_size_override("font_size", 24)
	v.add_theme_color_override("font_color", color)
	box.add_child(v)
	return card


func _on_quick_repair_pressed() -> void:
	var res := _state.repair_active_ship()
	if bool(res.get("ok", false)):
		repaired.emit()
		data_changed.emit("船体已修复并补满弹药，花费 %d 信用点" % int(res["spent"]))
	else:
		data_changed.emit(String(res.get("reason", "无需维修")))
	_refresh_chrome()
	if _active_app == &"profile" or _active_app == &"finance":
		select_app(_active_app)


func _on_input_device_changed(_device: InputPrompt.Device, _style: InputPrompt.JoyStyle) -> void:
	# 只就地刷新状态栏与提示文案，绝不在鼠标按下瞬间销毁并重建当前应用内的按钮。
	_refresh_chrome()
	if _active_app_node != null and _active_app_node.has_method("refresh_prompt_labels"):
		_active_app_node.call("refresh_prompt_labels")


func _mark_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
