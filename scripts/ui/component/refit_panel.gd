class_name RefitPanel
extends Control

## 机库改装面板：四槽武器换装（严格校验硬点规格）、舰体购买/切换、以及船体维修。

const ORBIT := preload("res://resource/ui/tablet/orbit.tres")

signal closed
signal refit_changed(message: String)

var _state: UniverseState
var _embedded: bool = false
var _selected_slot: int = 0

var _header_status: Label
var _shop_title: Label
var _slot_box: HBoxContainer
var _weapon_shop_box: VBoxContainer
var _ship_hangar_box: VBoxContainer
var _repair_btn: Button
var _feedback_label: Label


func setup(state: UniverseState, embedded: bool = false) -> void:
	_state = state
	_embedded = embedded


func _ready() -> void:
	if not _embedded:
		theme = ORBIT
	process_mode = Node.PROCESS_MODE_ALWAYS
	var host: Control
	if _embedded:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		host = self
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var dim := ColorRect.new()
		dim.color = Color(0.01, 0.02, 0.05, 0.74)
		add_child(dim)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var center := CenterContainer.new()
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var frame := PanelContainer.new()
		frame.custom_minimum_size = Vector2(1140.0, 720.0)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.04, 0.07, 0.13, 0.97)
		style.border_color = Color(1.0, 0.76, 0.35, 0.9)
		style.set_border_width_all(2)
		style.set_corner_radius_all(10)
		style.set_content_margin_all(20)
		frame.add_theme_stylebox_override("panel", style)
		center.add_child(frame)
		host = frame

	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 12)
	host.add_child(root)
	if _embedded:
		root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var header := HBoxContainer.new()
	root.add_child(header)

	var title := Label.new()
	title.text = "小红的机库改装台 · 武器装配与舰体切换"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color("#ffe9bb"))
	header.add_child(title)

	_repair_btn = Button.new()
	_repair_btn.pressed.connect(_on_repair_pressed)
	header.add_child(_repair_btn)

	if not _embedded:
		var close_btn := Button.new()
		close_btn.text = "关闭 %s" % InputPrompt.bracket(&"cancel")
		close_btn.pressed.connect(func() -> void: closed.emit())
		header.add_child(close_btn)

	_header_status = Label.new()
	_header_status.add_theme_color_override("font_color", Color("#a2b9b8"))
	root.add_child(_header_status)

	_slot_box = HBoxContainer.new()
	_slot_box.add_theme_constant_override("separation", 10)
	root.add_child(_slot_box)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 16)
	root.add_child(split)

	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(left_scroll)

	_weapon_shop_box = VBoxContainer.new()
	_weapon_shop_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weapon_shop_box.add_theme_constant_override("separation", 8)
	left_scroll.add_child(_weapon_shop_box)

	var right_scroll := ScrollContainer.new()
	right_scroll.custom_minimum_size = Vector2(466.0, 0.0)
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(right_scroll)

	_ship_hangar_box = VBoxContainer.new()
	_ship_hangar_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ship_hangar_box.add_theme_constant_override("separation", 10)
	right_scroll.add_child(_ship_hangar_box)

	_feedback_label = Label.new()
	_feedback_label.add_theme_color_override("font_color", Color("#92cbb0"))
	_feedback_label.text = "先在上方选中目标武器槽，再点击下方武器购买并安装。"
	root.add_child(_feedback_label)

	refresh()


func _slot_title(index: int) -> String:
	return "%s 槽" % InputPrompt.slot_label(index)


func refresh_prompt_labels() -> void:
	var loadout := _state.active_loadout()
	for i in _slot_box.get_child_count():
		var button := _slot_box.get_child(i) as Button
		var w: WeaponLoadout = loadout.weapons[i] if loadout != null and i < loadout.weapons.size() else null
		var w_label := "空槽" if w == null else "%s\n[%s·%s]" % [w.display_name, RpgCatalog.size_label(w.size), RpgCatalog.kind_label(w.kind)]
		button.text = "%s\n%s" % [_slot_title(i), w_label]
	_shop_title.text = "武器货架（点击直接装入 %s）" % _slot_title(_selected_slot)


func refresh() -> void:
	if _state == null:
		return
	var info := _state.active_ship_info()
	var loadout := _state.active_loadout()
	var sizes_str: PackedStringArray = []
	for sz in _state.active_accepted_sizes():
		sizes_str.append(RpgCatalog.size_label(sz))
	_header_status.text = "当前座驾: %s  |  HP: %d/%d  |  护盾: %.0f  |  硬点规格: %s  |  信用点: %d" % [
		String(info.get("name", "")),
		_state.active_ship_hp,
		loadout.hp_max if loadout != null else 0,
		loadout.shield_max if loadout != null else 0.0,
		"/".join(sizes_str),
		_state.credits,
	]

	var cost := _state.repair_cost()
	_repair_btn.disabled = cost <= 0
	_repair_btn.text = "舰体完好" if cost <= 0 else "维修船体 (%d 信用点)" % cost

	for child in _slot_box.get_children():
		_slot_box.remove_child(child)
		child.queue_free()
	for i in 4:
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0.0, 68.0)
		btn.theme_type_variation = &"Active" if i == _selected_slot else &""
		btn.pressed.connect(func() -> void:
			_selected_slot = i
			refresh()
		)
		_slot_box.add_child(btn)

	for child in _weapon_shop_box.get_children():
		_weapon_shop_box.remove_child(child)
		child.queue_free()
	_shop_title = Label.new()
	refresh_prompt_labels()
	_shop_title.add_theme_color_override("font_color", Color("#efbb69"))
	_weapon_shop_box.add_child(_shop_title)

	for entry in _state.weapon_shop:
		var wid: StringName = entry["id"]
		var price := int(entry["price"])
		var wdef := entry["loadout"] as WeaponLoadout
		var accepted := _state.can_equip_size_on_active_ship(wdef.size)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var card := PanelContainer.new()
		_weapon_shop_box.add_child(card)
		card.add_child(row)

		var lbl := Label.new()
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s (%d 信用点)\n%s · 伤害 %d · 冷却 %.2fs" % [wdef.display_name, price, String(entry["summary"]), wdef.damage, wdef.cooldown]
		lbl.add_theme_color_override("font_color", Color("#f3e7cc") if accepted else Color("#ef9477"))
		row.add_child(lbl)

		var buy_btn := Button.new()
		buy_btn.text = "购买并装配" if accepted else "规格不符(试装)"
		buy_btn.custom_minimum_size = Vector2(192.0, 48.0)
		buy_btn.pressed.connect(func() -> void: _on_buy_weapon(wid))
		row.add_child(buy_btn)

	if not _state.owned_weapons.is_empty():
		var owned_title := Label.new()
		owned_title.text = "机库拆下备件（免费换回）"
		owned_title.add_theme_color_override("font_color", Color("#efbb69"))
		_weapon_shop_box.add_child(owned_title)
		for idx in _state.owned_weapons.size():
			var spare := _state.owned_weapons[idx]
			var srow := HBoxContainer.new()
			_weapon_shop_box.add_child(srow)
			var slbl := Label.new()
			slbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slbl.text = "%s [%s·%s]" % [spare.display_name, RpgCatalog.size_label(spare.size), RpgCatalog.kind_label(spare.kind)]
			srow.add_child(slbl)
			var eq_btn := Button.new()
			eq_btn.text = "装入槽位"
			eq_btn.pressed.connect(func() -> void: _on_equip_owned(idx))
			srow.add_child(eq_btn)

	for child in _ship_hangar_box.get_children():
		_ship_hangar_box.remove_child(child)
		child.queue_free()
	var hangar_title := Label.new()
	hangar_title.text = "舰体机库（买新舰保留旧舰）"
	hangar_title.add_theme_color_override("font_color", Color("#efbb69"))
	_ship_hangar_box.add_child(hangar_title)

	var ship_ids: Array[StringName] = [&"starter_fighter", &"battlecruiser"]
	for sid in ship_ids:
		var sinfo: Dictionary = _state.ship_catalog[sid]
		var owned: bool = _state.owned_ships.has(sid)
		var is_active: bool = _state.active_ship_id == sid
		var card := PanelContainer.new()
		var cstyle := StyleBoxFlat.new()
		cstyle.bg_color = Color("#103332") if is_active else Color("#0e202a")
		cstyle.border_color = Color("#78b897") if is_active else Color("#28414a")
		cstyle.set_border_width_all(2 if is_active else 1)
		cstyle.set_corner_radius_all(8)
		cstyle.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", cstyle)
		_ship_hangar_box.add_child(card)

		var cbox := VBoxContainer.new()
		cbox.add_theme_constant_override("separation", 6)
		card.add_child(cbox)

		var sl := Label.new()
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.text = "%s\n货舱 %d 格 · %s" % [String(sinfo["name"]), int(sinfo["cargo_capacity"]), String(sinfo["summary"])]
		cbox.add_child(sl)

		var sbtn := Button.new()
		sbtn.custom_minimum_size = Vector2(0.0, 40.0)
		if is_active:
			sbtn.text = "当前正在驾驶"
			sbtn.disabled = true
		elif owned:
			sbtn.text = "切换驾驶此舰"
			sbtn.pressed.connect(func() -> void: _on_select_ship(sid))
		else:
			sbtn.text = "全款购买并切换 (%d 信用点)" % int(sinfo["price"])
			sbtn.pressed.connect(func() -> void: _on_select_ship(sid))
		cbox.add_child(sbtn)


func _on_buy_weapon(wid: StringName) -> void:
	var res := _state.buy_and_equip_weapon(wid, _selected_slot)
	if bool(res.get("ok", false)):
		var msg := "已将「%s」安装到 %s" % [String(res["weapon_name"]), _slot_title(_selected_slot)]
		_feedback_label.text = msg
		refit_changed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "装配失败"))
	refresh()


func _on_equip_owned(idx: int) -> void:
	var res := _state.equip_owned_weapon(idx, _selected_slot)
	if bool(res.get("ok", false)):
		var msg := "已换回备件「%s」至 %s" % [String(res["weapon_name"]), _slot_title(_selected_slot)]
		_feedback_label.text = msg
		refit_changed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "装配失败"))
	refresh()


func _on_select_ship(sid: StringName) -> void:
	var res := _state.buy_or_switch_ship(sid)
	if bool(res.get("ok", false)):
		var msg := "当前座驾已切换为「%s」" % String(res["ship_name"])
		_feedback_label.text = msg
		refit_changed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "切换失败"))
	refresh()


func _on_repair_pressed() -> void:
	var res := _state.repair_active_ship()
	if bool(res.get("ok", false)):
		var msg := "船体已修复至满耐久，花费 %d 信用点" % int(res["spent"])
		_feedback_label.text = msg
		refit_changed.emit(msg)
	else:
		_feedback_label.text = String(res.get("reason", "无需维修"))
	refresh()
