extends HBoxContainer

var _state: UniverseState


func _ready() -> void:
	refresh()


func _row(target: Label, key: String, value: String) -> void:
	target.text += "\n\n" + key + "    " + value


func _paragraph(target: Label, value: String) -> void:
	target.text += "\n\n" + value


func refresh() -> void:
	var ship := $Captain/Scroll/Details as Label
	ship.text = "从星际大厂毕业，用 N+1 赔偿金买下二手战机，闯荡深空。"
	var loadout := _state.active_loadout()
	_row(ship, String(_state.active_ship_info().get("name", "未知")), "武器已展开" if _state.weapons_armed else "安全巡航")
	_row(ship, "舰体耐久", "%d / %d" % [_state.active_ship_hp, loadout.hp_max if loadout else 0])
	_row(ship, "护盾上限", "%.0f" % (loadout.shield_max if loadout else 0.0))
	_row(ship, "编队僚机", "小蓝 · 护航中" if _state.is_wingmate_recruited(&"bailu") else "暂无 · 可在启明港酒馆招募")

	_paragraph(ship, "武器装配")
	for i in 4:
		var w: WeaponLoadout = loadout.weapons[i] if loadout != null and i < loadout.weapons.size() else null
		var name_text := "空槽"
		var ammo := ""
		if w != null:
			var saved := _state.active_ship_weapon_ammo[i] if i < _state.active_ship_weapon_ammo.size() else -1
			ammo = "%d / %d" % [w.max_ammo if saved < 0 else saved, w.max_ammo]
			name_text = "%s  ·  %s%s" % [w.display_name, RpgCatalog.size_label(w.size), RpgCatalog.kind_label(w.kind)]
		_row(ship, InputPrompt.slot_label(i) + "  " + name_text, ammo)
	var cargo := $Log/Scroll/Details as Label
	cargo.text = "货舱    %d / %d" % [_state.used_cargo(), _state.cargo_capacity()]
	if _state.used_cargo() == 0:
		_paragraph(cargo, "货舱空空如也，去赤铁矿带或启明港倒点货吧。")
	for cid in _state.cargo:
		var qty := int(_state.cargo[cid])
		if qty > 0:
			var def := _state.commodities.get(cid) as CommodityDef
			_row(cargo, def.display_name if def else String(cid), "× %d" % qty)
	if bool(_state.story_flags.get("xingjian_angel_voucher", false)):
		_paragraph(cargo, "凭证 · 星见动力天使轮原始股手写凭证")
	var quests := cargo
	_paragraph(quests, "任务日志")
	for qid in [&"quest_startup_cells", &"quest_rim_pirates"]:
		var q := _state.quest_for(qid)
		if q != null:
			_row(quests, q.title, q.status_label())
			_paragraph(quests, q.description)
