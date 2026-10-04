extends "res://scripts/test/automated_check_tree.gd"

## 真实窗口加载 F6 场景，注入同一输入动作验证 QWER、推进、击杀与 HUD 绑定。
var _failures: PackedStringArray = []
var _watch_window: bool = false
var _focus_lost_frames: int = 0
var _minimized_frames: int = 0

func _process(_delta: float) -> bool:
	if _watch_window:
		if not root.has_focus():
			_focus_lost_frames += 1
		if root.mode == Window.MODE_MINIMIZED:
			_minimized_frames += 1
	return false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load("res://scene/test/ship_loadout_test.tscn") as PackedScene
	var ground := scene.instantiate() as Ground
	root.add_child(ground)
	current_scene = ground
	await create_timer(2.0).timeout
	var player := ground.get_player_ship() as Ship
	print("loadout player_available=%s window_focused=%s" % [player != null, root.has_focus()])
	if player == null or not root.has_focus():
		_failures.append("player or focused window missing")
		_finish()
		return
	_watch_window = true
	var requested_npc := OS.get_environment("COMBAT_NPC_BACKEND")
	var expect_native_npc := requested_npc == "native" or ((requested_npc.is_empty() or requested_npc == "auto") and NpcPilot.native_auto_supported())
	var npc_count: int = 0
	for npc in ground.get_node("NpcShips").get_children():
		var pilot := npc.get_node_or_null("Pilot") as NpcPilot
		if pilot != null:
			npc_count += 1
			if pilot.active_decision_backend() != ("native" if expect_native_npc else "script"):
				_failures.append("loadout NPC used unexpected decision backend")
		npc.process_mode = Node.PROCESS_MODE_DISABLED
	if npc_count == 0 or NpcPilot.native_errors > 0:
		_failures.append("loadout NPC backend unavailable or unhealthy")
	print("loadout NPC backend=%s pilots=%s" % ["native" if expect_native_npc else "script", npc_count])
	var target := ground.get_node("NpcShips/NpcShip6") as Ship
	# 先朝左、再朝右，避免初始朝右让失效鼠标输入也通过验收。
	target.global_position = player.global_position + Vector2(-80, 0)
	Input.warp_mouse(player.get_viewport().get_canvas_transform() * target.global_position)
	await create_timer(1.0).timeout
	if player.facing_direction().dot(Vector2.LEFT) < 0.95:
		_failures.append("mouse aim did not turn left toward target")
	target.global_position = player.global_position + Vector2(80, 0)
	target.hp = 100000
	target.shield = 0.0
	Input.warp_mouse(player.get_viewport().get_canvas_transform() * target.global_position)
	await create_timer(1.0).timeout
	print("aim focus=%s mouse=%s ship=%s facing=%s" % [player.get_window().has_focus(), player.get_global_mouse_position(), player.global_position, player.facing_direction()])
	if player.facing_direction().dot(Vector2.RIGHT) < 0.95:
		_failures.append("mouse aim did not turn toward target")
	var slot_keys: Array[Key] = [KEY_Q, KEY_W, KEY_E, KEY_R]
	for slot in 4:
		var weapon := player.weapon_slots[slot].weapon
		var before := weapon.ammo
		_inject_key(slot_keys[slot], true)
		await create_timer(0.1).timeout
		_inject_key(slot_keys[slot], false)
		await create_timer(0.15).timeout
		if weapon.ammo >= before:
			_failures.append("slot %s did not spend ammo" % slot)
	var origin := player.global_position
	_inject_mouse_button(MOUSE_BUTTON_LEFT, true)
	await create_timer(0.3).timeout
	_inject_mouse_button(MOUSE_BUTTON_LEFT, false)
	if player.global_position.distance_to(origin) < 1.0:
		_failures.append("thrust did not move ship")
	for slot in player.weapon_slots:
		if slot.weapon is LaserWeapon:
			(slot.weapon as LaserWeapon).stop_casting()
	# 冷却结束后重置固定目标位置，只用动能弹完成最后的击杀。
	await create_timer(0.6).timeout
	target.global_position = player.global_position + Vector2(100, 0)
	target.hp = 1
	target.shield = 0.0
	player.velocity = Vector2.ZERO
	Input.warp_mouse(player.get_viewport().get_canvas_transform() * target.global_position)
	await create_timer(0.2).timeout
	_inject_key(KEY_Q, true)
	await create_timer(0.1).timeout
	_inject_key(KEY_Q, false)
	await create_timer(0.6).timeout
	if is_instance_valid(target) and not target.is_dead:
		_failures.append("stationary target not killed by kinetic shot")
	var hud := ground.player_hud as ShipAmmoHud
	if hud == null or hud.subject != player or hud.slot_rows.size() != 4:
		_failures.append("HUD not bound to player/four slots")
	var out := OS.get_environment("CPP_DRAW_OUT")
	DirAccess.make_dir_recursive_absolute(out)
	root.get_texture().get_image().save_png(out.path_join("loadout.png"))
	var candidate_backend: String = ground.combat_roster.active_candidate_backend()
	var requested_candidate := OS.get_environment("COMBAT_CANDIDATE_BACKEND")
	var expect_native := requested_candidate == "native" or (requested_candidate == "auto" and OS.get_name() == "macOS")
	if expect_native and (candidate_backend != "native" or not ground.combat_roster.last_error.is_empty()):
		_failures.append("loadout did not use a healthy native candidate backend")
	print("ship_loadout_draw_check draw=%s candidate=%s" % [ground.projectile_pool.active_draw_backend(), candidate_backend])
	ground.queue_free()
	scene = null
	await process_frame
	await process_frame
	_finish()


func _inject_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	GUIDE.inject_input(event)


func _inject_mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	GUIDE.inject_input(event)


func _finish() -> void:
	_watch_window = false
	print("loadout window focus_lost_frames=%d minimized_frames=%d" % [_focus_lost_frames, _minimized_frames])
	if _focus_lost_frames > 0 or _minimized_frames > 0:
		_failures.append("window lost focus or was minimized during acceptance")
	if _failures.is_empty():
		print("ship_loadout_draw_check: OK")
		finish_check.call_deferred(0)
	else:
		for failure in _failures:
			push_error(failure)
		finish_check.call_deferred(1)
