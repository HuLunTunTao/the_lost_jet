extends "res://scripts/test/automated_check_tree.gd"

## 首版太空歌剧 RPG 切片自动化验收：
## 覆盖开始页入口、2D 空间站行走与交互、像素行走图加载、NPC 对话/任务、
## 3 重力井跃迁、动态库存定价、WeaponSlot 跨类型与规格拒装、换舰、NpcEscort 僚机护航与干净退出。

const _Assert := preload("res://scripts/test/check_assert.gd")

var _failures: PackedStringArray = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	# 1. 验证开始页同时保留招新入口与新增 RPG 入口
	var home_packed := load("res://scene/ui/page/start_page.tscn") as PackedScene
	_Assert.keep(home_packed != null, "start_page.tscn missing", _failures)
	if home_packed == null:
		_finish()
		return
	var home := home_packed.instantiate() as Control
	root.add_child(home)
	current_scene = home
	await process_frame
	_Assert.keep(home.get_node_or_null("Content/ChallengeButton") != null, "ChallengeButton missing on StartPage", _failures)
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.UI_PAGE, "StartPage should set InputMode.UI_PAGE", _failures)
	var rpg_btn := home.get_node_or_null("Content/RpgButton") as Button
	_Assert.keep(rpg_btn != null, "RpgButton missing on StartPage", _failures)
	if rpg_btn == null:
		_finish()
		return

	# 2. 点击 RPG 按钮进入启明综合空间站（2D 俯视角步行场景）
	rpg_btn.pressed.emit()
	var station := await _wait_for_scene("StationInterior") as StationInterior
	_Assert.keep(station != null, "RpgButton did not enter StationInterior", _failures)
	if station == null:
		_finish()
		return

	var avatar := station.get_avatar()
	_Assert.keep(avatar != null, "StationAvatar missing", _failures)
	var avatar_sprite := avatar.get_node_or_null("AvatarSprite") as Sprite2D
	_Assert.keep(avatar_sprite != null and avatar_sprite.texture != null and avatar_sprite.hframes == 4 and avatar_sprite.vframes == 4, "StationAvatar 4x4 girl sprite sheet not loaded", _failures)
	for iid in [&"ship_pad", &"npc_lingyin", &"trade_desk", &"npc_xingjian", &"news_board", &"npc_ajiu", &"npc_bailu"]:
		_Assert.keep(station.get_interactable(iid) != null, "missing station interactable %s" % String(iid), _failures)

	# 3. 触发 NPC 对话、资讯大屏并检验输入状态机与多模态栈隔离
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.STATION_WALK, "StationInterior should set InputMode.STATION_WALK", _failures)
	station.trigger_interactable(&"npc_xingjian")
	await process_frame
	_Assert.keep(station.get("_active_modal") is DialoguePanel, "xingjian did not open DialoguePanel", _failures)
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.UI_MODAL and PlayerInputService.top_modal() == &"dialogue", "DialoguePanel should push UI_MODAL dialogue", _failures)
	# 验证多层模态栈：再压入 refit 后弹出 refit 仍保持 UI_MODAL，弹出 dialogue 才恢复 STATION_WALK
	PlayerInputService.push_modal(&"refit")
	_Assert.keep(PlayerInputService.modal_depth() == 2 and PlayerInputService.top_modal() == &"refit", "nested modal push failed", _failures)
	PlayerInputService.pop_modal(&"refit")
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.UI_MODAL and PlayerInputService.top_modal() == &"dialogue", "popping top modal should keep underlying dialogue modal active", _failures)
	station.close_active_modal()
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.STATION_WALK, "closing dialogue should restore STATION_WALK", _failures)
	station.trigger_interactable(&"news_board")
	await process_frame
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.UI_MODAL, "news_board should enter UI_MODAL", _failures)
	station.close_active_modal()
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.STATION_WALK, "closing news_board should restore STATION_WALK", _failures)

	var state := RpgSession.ensure_state()
	_Assert.keep(state.accept_quest(&"quest_startup_cells"), "failed to accept quest_startup_cells", _failures)
	_Assert.keep(state.accept_quest(&"quest_rim_pirates"), "failed to accept quest_rim_pirates", _failures)
	var hire_res := state.recruit_wingmate(&"bailu")
	_Assert.keep(bool(hire_res.get("ok", false)) and state.is_wingmate_recruited(&"bailu"), "failed to recruit wingmate bailu", _failures)

	# 模拟在 STATION_WALK 下尝试触发 slot 1 激光按键，状态机必须忽略且不递增代数
	var gen_before := int(PlayerInputService._press_generations.get(&"ship_fire_slot_1", 0))
	PlayerInputService._record_just_pressed(&"ship_fire_slot_1")
	_Assert.keep(int(PlayerInputService._press_generations.get(&"ship_fire_slot_1", 0)) == gen_before, "STATION_WALK should not record ship fire press generations", _failures)

	# 4. 机库登舰出港 -> 启明港重力井战场
	station.trigger_interactable(&"ship_pad")
	var hub_ground := await _wait_for_scene("GravityWellGround") as GravityWellGround
	_Assert.keep(hub_ground != null, "undock did not enter GravityWellGround", _failures)
	if hub_ground == null:
		_finish()
		return
	await process_frame
	await process_frame
	_Assert.keep(PlayerInputService.current_mode() == PlayerInputService.InputMode.SPACE_FLIGHT, "GravityWellGround should set InputMode.SPACE_FLIGHT", _failures)
	var hub_player := hub_ground.get_player_ship() as Ship
	_Assert.keep(hub_player != null and hub_ground.player_hud != null, "GravityWellGround did not spawn player or bind HUD", _failures)
	_Assert.keep(hub_player.weapon_slots.size() >= 2 and hub_player.weapon_slots[1].ammo == hub_player.weapon_slots[1].max_ammo, "stale station W press fired slot 1 laser on undock", _failures)
	_Assert.keep(hub_ground.get_wingmates().size() == 1, "expected 1 recruited wingmate in GravityWellGround", _failures)
	_Assert.keep(hub_ground.get_node_or_null("WorldObjects/PlayerWingEscort") is NpcEscort, "NpcEscort missing for recruited wingmate", _failures)
	var main_station := hub_ground.get_node_or_null("WorldObjects/MainSpaceStation") as SpaceStation
	_Assert.keep(main_station != null and main_station.has_signal("ship_entered_portal"), "SpaceStation portal signal missing", _failures)

	# 验证星图打开时进入 UI_MODAL + 暂停世界、居中且 3 个节点按钮完全位于画布内，关闭时恢复 SPACE_FLIGHT
	hub_ground.open_starmap(true)
	await process_frame
	await process_frame
	_Assert.keep(paused and PlayerInputService.current_mode() == PlayerInputService.InputMode.UI_MODAL and PlayerInputService.top_modal() == &"starmap", "opening starmap should enter UI_MODAL and pause tree", _failures)
	var starmap := hub_ground.get("_active_modal") as StarmapPanel
	_Assert.keep(starmap != null, "active modal is not StarmapPanel", _failures)
	if starmap != null:
		var view_rect := hub_ground.get_viewport_rect()
		var frame_rect := starmap.get_frame_rect()
		var center_err := (frame_rect.get_center() - view_rect.get_center()).length()
		_Assert.keep(frame_rect.position.x >= 0.0 and frame_rect.position.y >= 0.0 and center_err < 40.0, "starmap frame not centered in viewport: frame=%s view=%s" % [frame_rect, view_rect], _failures)
		var canvas := starmap.get_map_canvas()
		var canvas_rect := canvas.get_global_rect()
		for wid in state.wells:
			var btn := canvas.get_node_or_null("WellBtn_%s" % String(wid)) as Control
			_Assert.keep(btn != null and canvas_rect.encloses(btn.get_global_rect()), "starmap well button %s overflows map canvas" % String(wid), _failures)
	hub_ground.close_active_modal()
	await process_frame
	_Assert.keep(not paused and PlayerInputService.current_mode() == PlayerInputService.InputMode.SPACE_FLIGHT, "closing starmap should restore SPACE_FLIGHT and unpause tree", _failures)

	# 5. 跃迁到赤铁矿带 -> 港口终端买电池（校验库存浮动涨价）-> 返港交付任务
	RpgSession.enter_gravity_well(&"red_iron_belt", &"jump_gate")
	var belt_ground := await _wait_for_scene("GravityWellGround") as GravityWellGround
	_Assert.keep(belt_ground != null and state.current_well_id == &"red_iron_belt", "failed to jump to red_iron_belt", _failures)
	await process_frame
	var iron_market := state.market_for(&"red_iron_station")
	var cell_price_before := iron_market.buy_price(&"fusion_cell")
	var buy_res := state.buy_commodity(&"red_iron_station", &"fusion_cell", 4)
	_Assert.keep(bool(buy_res.get("ok", false)) and state.cargo_qty(&"fusion_cell") == 4, "failed to buy 4 fusion_cell", _failures)
	_Assert.keep(iron_market.buy_price(&"fusion_cell") > cell_price_before, "buy price did not rise after reducing stock", _failures)
	_Assert.keep(state.quest_for(&"quest_startup_cells").status == RpgQuestState.Status.READY_TO_TURN_IN, "cell quest should be ready to turn in", _failures)

	# 校验货舱上限拦截
	var over_buy := state.buy_commodity(&"red_iron_station", &"red_iron_ore", 99)
	_Assert.keep(not bool(over_buy.get("ok", false)), "over-capacity purchase should be rejected", _failures)

	# 飞回启明港并停靠进站
	RpgSession.enter_gravity_well(&"qiming_hub", &"jump_gate")
	var hub_return := await _wait_for_scene("GravityWellGround") as GravityWellGround
	_Assert.keep(hub_return != null, "failed to return to qiming_hub", _failures)
	await process_frame
	hub_return.request_dock()
	var station_again := await _wait_for_scene("StationInterior") as StationInterior
	_Assert.keep(station_again != null, "failed to dock back into StationInterior", _failures)

	# 交付星见任务，检查信用点与原始股凭证旗标
	var credits_before_turnin := state.credits
	var turnin_cells := state.turn_in_quest(&"quest_startup_cells")
	_Assert.keep(bool(turnin_cells.get("ok", false)), "failed to turn in quest_startup_cells", _failures)
	_Assert.keep(state.credits == credits_before_turnin + 950, "cell quest reward credits mismatch", _failures)
	_Assert.keep(bool(state.story_flags.get("xingjian_angel_voucher", false)), "xingjian_angel_voucher story flag not set", _failures)

	# 6. 机库改装：校验战机拒装 HEAVY、允许跨 Kind 装 LASER、换巡洋舰后允许装 HEAVY
	state.credits += 4000
	var reject_heavy := state.buy_and_equip_weapon(&"heavy_railgun", 0)
	_Assert.keep(not bool(reject_heavy.get("ok", false)), "starter fighter should reject HEAVY railgun", _failures)
	var buy_laser := state.buy_and_equip_weapon(&"overclock_laser", 0)
	_Assert.keep(bool(buy_laser.get("ok", false)), "starter fighter should accept MEDIUM overclock_laser", _failures)
	_Assert.keep(state.active_loadout().weapons[0].kind == WeaponLoadout.Kind.LASER, "slot 0 loadout not updated to LASER", _failures)

	# 验证 WeaponSlot 实例跨 Kind 切换（PROJECTILE -> LASER -> MELEE）
	var live_slot := WeaponSlot.new()
	live_slot.accepted_sizes = [WeaponLoadout.Size.LIGHT, WeaponLoadout.Size.MEDIUM]
	root.add_child(live_slot)
	live_slot.apply_definition(state.weapon_shop[0]["loadout"] as WeaponLoadout)
	_Assert.keep(live_slot.weapon is ProjectileWeapon, "WeaponSlot did not create ProjectileWeapon", _failures)
	live_slot.apply_definition(state.weapon_shop[2]["loadout"] as WeaponLoadout)
	_Assert.keep(live_slot.weapon is LaserWeapon, "WeaponSlot did not swap ProjectileWeapon -> LaserWeapon", _failures)
	live_slot.apply_definition(state.weapon_shop[3]["loadout"] as WeaponLoadout)
	_Assert.keep(live_slot.weapon is MeleeWeapon, "WeaponSlot did not swap LaserWeapon -> MeleeWeapon", _failures)
	live_slot.queue_free()

	var buy_cruiser := state.buy_or_switch_ship(&"battlecruiser")
	_Assert.keep(bool(buy_cruiser.get("ok", false)) and state.active_ship_id == &"battlecruiser", "failed to purchase/switch battlecruiser", _failures)
	_Assert.keep(state.cargo_capacity() == 45, "battlecruiser cargo capacity expected 45", _failures)
	var equip_heavy := state.buy_and_equip_weapon(&"heavy_railgun", 3)
	_Assert.keep(bool(equip_heavy.get("ok", false)), "battlecruiser should accept HEAVY railgun", _failures)

	# 7. 跃迁到碎星边缘 -> 检验巡洋舰 + 僚机 + 3 海盗生成及赏金结算
	RpgSession.enter_gravity_well(&"shattered_rim", &"jump_gate")
	var rim_ground := await _wait_for_scene("GravityWellGround") as GravityWellGround
	_Assert.keep(rim_ground != null and state.current_well_id == &"shattered_rim", "failed to jump to shattered_rim", _failures)
	await process_frame
	await process_frame
	var rim_player := rim_ground.get_player_ship() as Ship
	_Assert.keep(rim_player is BattlecruiserShip, "player did not spawn as BattlecruiserShip after buying it", _failures)
	_Assert.keep(rim_ground.get_wingmates().size() == 1, "wingmate did not follow to shattered_rim", _failures)
	_Assert.keep(rim_ground.get_pirates().size() == 3, "expected 3 pirates in shattered_rim, got %d" % rim_ground.get_pirates().size(), _failures)

	# 模拟击毁 3 艘海盗，触发任务完成并结清赏金
	var pirates := rim_ground.get_pirates().duplicate()
	for pirate in pirates:
		if is_instance_valid(pirate) and not pirate.is_dead:
			CombatDamage.apply_to(pirate, 999999.0, CombatDamage.Type.UNTYPED)
	await process_frame
	_Assert.keep(state.quest_for(&"quest_rim_pirates").status == RpgQuestState.Status.READY_TO_TURN_IN, "pirate bounty quest should be ready after 3 kills", _failures)
	var bounty_res := state.turn_in_quest(&"quest_rim_pirates")
	_Assert.keep(bool(bounty_res.get("ok", false)), "failed to turn in quest_rim_pirates", _failures)

	_finish()


func _wait_for_scene(expected_class_name: String) -> Node:
	for _i in 24:
		await process_frame
		if current_scene != null and is_instance_valid(current_scene):
			var script_obj: Variant = current_scene.get_script()
			if script_obj is Script and (script_obj as Script).get_global_name() == StringName(expected_class_name):
				return current_scene
	return null


func _finish() -> void:
	if _failures.is_empty():
		print("rpg_mvp_check: OK")
		finish_check(0)
	else:
		for f in _failures:
			push_error("rpg_mvp_check FAIL: %s" % f)
		finish_check(1)
