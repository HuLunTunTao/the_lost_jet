class_name RefitPanel
extends Control

## 机库改装面板：四槽武器换装（严格校验硬点规格）、舰体购买/切换、以及船体维修。


signal closed
signal knowledge_requested(key: String, filter: String)

signal refit_changed(message: String)

var _state: UniverseState
var _selected_slot: int = 0

var _header_status: Label
var _shop_title: Label
var _slot_box: HBoxContainer
var _weapon_shop_box: VBoxContainer
var _ship_hangar_box: VBoxContainer
var _repair_btn: Button
var _feedback_label: Label


func setup(state: UniverseState, _embedded: bool = false) -> void:
	_state = state


func _ready() -> void:
	_repair_btn = $Layout/Header/Repair
	_repair_btn.pressed.connect(_on_repair_pressed)
	_header_status = $Layout/Status
	_slot_box = $Layout/Slots
	_weapon_shop_box = $Layout/Split/Weapons/List
	_ship_hangar_box = $Layout/Split/Hangar/List
	_feedback_label = $Layout/Feedback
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
	var focus := get_viewport().gui_get_focus_owner()
	var path := get_path_to(focus) if focus and is_ancestor_of(focus) else NodePath()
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
		var btn := preload("res://scene/ui/component/tablet/app/action.tscn").instantiate() as Button
		btn.name = "Slot%d" % i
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
	_shop_title = preload("res://scene/ui/component/tablet/app/info.tscn").instantiate()
	refresh_prompt_labels()
	_shop_title.add_theme_color_override("font_color", Color("#efbb69"))
	_weapon_shop_box.add_child(_shop_title)

	for entry in _state.weapon_shop:
		var wid: StringName = entry["id"]
		var price := int(entry["price"])
		var wdef := entry["loadout"] as WeaponLoadout
		var accepted := _state.can_equip_size_on_active_ship(wdef.size)
		var card := preload("res://scene/ui/component/tablet/app/refit/weapon.tscn").instantiate()
		card.name = wid
		_weapon_shop_box.add_child(card)
		var lbl := card.get_node("Body/Detail") as Label
		var name_link := KnowledgeLink.new()
		name_link.text = wdef.display_name
		name_link.configure(KnowledgeRef.key("weapon",wid),knowledge_requested.emit,not knowledge_requested.get_connections().is_empty())
		card.get_node("Body").add_child(name_link)
		card.get_node("Body").move_child(name_link,0)
		lbl.text = "价格 %d 信用点\n%s · 伤害 %d · 冷却 %.2fs" % [price, String(entry["summary"]), wdef.damage, wdef.cooldown]
		lbl.add_theme_color_override("font_color", Color("#f3e7cc") if accepted else Color("#ef9477"))

		var buy_btn := card.get_node("Body/Action") as Button
		buy_btn.text = "购买并装配" if accepted else "规格不符(试装)"
		buy_btn.custom_minimum_size = Vector2(192.0, 48.0)
		buy_btn.pressed.connect(func() -> void: _on_buy_weapon(wid))

	if not _state.owned_weapons.is_empty():
		var owned_title := preload("res://scene/ui/component/tablet/app/info.tscn").instantiate() as Label
		owned_title.text = "机库拆下备件（免费换回）"
		owned_title.add_theme_color_override("font_color", Color("#efbb69"))
		_weapon_shop_box.add_child(owned_title)
		for idx in _state.owned_weapons.size():
			var spare := _state.owned_weapons[idx]
			var srow := preload("res://scene/ui/component/tablet/app/row.tscn").instantiate() as HBoxContainer
			_weapon_shop_box.add_child(srow)
			var slbl := preload("res://scene/ui/component/tablet/app/info.tscn").instantiate() as Label
			slbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slbl.text = "%s [%s·%s]" % [spare.display_name, RpgCatalog.size_label(spare.size), RpgCatalog.kind_label(spare.kind)]
			srow.add_child(slbl)
			var eq_btn := preload("res://scene/ui/component/tablet/app/action.tscn").instantiate() as Button
			eq_btn.text = "装入槽位"
			eq_btn.pressed.connect(func() -> void: _on_equip_owned(idx))
			srow.add_child(eq_btn)

	for child in _ship_hangar_box.get_children():
		_ship_hangar_box.remove_child(child)
		child.queue_free()
	var hangar_title := preload("res://scene/ui/component/tablet/app/info.tscn").instantiate() as Label
	hangar_title.text = "舰体机库（买新舰保留旧舰）"
	hangar_title.add_theme_color_override("font_color", Color("#efbb69"))
	_ship_hangar_box.add_child(hangar_title)

	var ship_ids: Array[StringName] = [&"starter_fighter", &"battlecruiser"]
	for sid in ship_ids:
		var sinfo: Dictionary = _state.ship_catalog[sid]
		var owned: bool = _state.owned_ships.has(sid)
		var is_active: bool = _state.active_ship_id == sid
		var card := preload("res://scene/ui/component/tablet/app/refit/ship.tscn").instantiate() as PanelContainer
		card.name = sid
		var cstyle := StyleBoxFlat.new()
		cstyle.bg_color = Color("#103332") if is_active else Color("#0e202a")
		cstyle.border_color = Color("#78b897") if is_active else Color("#28414a")
		cstyle.set_border_width_all(2 if is_active else 1)
		cstyle.set_corner_radius_all(8)
		cstyle.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", cstyle)
		_ship_hangar_box.add_child(card)

		var sl := card.get_node("Body/Detail") as Label
		var name_link := KnowledgeLink.new()
		name_link.text = str(sinfo.name)
		name_link.configure(KnowledgeRef.key("ship",sid),knowledge_requested.emit,not knowledge_requested.get_connections().is_empty())
		card.get_node("Body").add_child(name_link)
		card.get_node("Body").move_child(name_link,0)
		sl.text = "货舱 %d 格 · %s" % [int(sinfo["cargo_capacity"]), String(sinfo["summary"])]

		var sbtn := card.get_node("Body/Action") as Button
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

	if not path.is_empty() and has_node(path):
		get_node(path).grab_focus()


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
