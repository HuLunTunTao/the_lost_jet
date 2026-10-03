extends "res://scripts/test/automated_check_tree.gd"

## Headless：拦截解误差 < 1px；flee 双阈值滞回无抖动。
## preload 避免依赖尚未写入的 global class cache。

const _Profile := preload("res://scripts/entity/ship/npc/npc_profile.gd")
const _WeaponPolicy := preload("res://scripts/entity/ship/npc/npc_weapon_policy.gd")
const _Pilot := preload("res://scripts/entity/ship/npc/npc_pilot.gd")
const _Perception := preload("res://scripts/entity/ship/npc/npc_perception.gd")
const _Intent := preload("res://scripts/entity/ship/npc/npc_intent.gd")
const DUEL_HP := 8000
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")


var _duel_root: Node
var _aim_prev: Dictionary = {}
var _aim_dprev: Dictionary = {}
var _aim_samples: int = 0
var _aim_flips: int = 0
var _aim_reversals: int = 0
var _aim_sum_deg: float = 0.0
var _aim_max_deg: float = 0.0
var _thrust_prev: Dictionary = {}
var _thrust_flips: int = 0
var _warmup_left: int = 40
var _sample_left: int = 120
var _scene_failures: PackedStringArray = []
var _pos_start: Dictionary = {}
var _max_moved: float = 0.0
var _thrust_on_samples: int = 0
var _speed_sum: float = 0.0
var _speed_n: int = 0


func _initialize() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_intercept())
	failures.append_array(_check_flee_hysteresis())
	failures.append_array(_check_weapon_ranges())
	failures.append_array(_check_bold_range())
	failures.append_array(_check_intent_reset())
	if not failures.is_empty():
		_finish(failures)
		return
	var packed := load("res://scene/test/npc_ai_duel.tscn") as PackedScene
	if packed == null:
		failures.append("npc_ai_duel.tscn failed to load")
		_finish(failures)
		return
	var loadout_test := load("res://scene/test/ship_loadout_test.tscn") as PackedScene
	if loadout_test == null:
		failures.append("ship_loadout_test.tscn failed to load")
		_finish(failures)
		return
	_duel_root = packed.instantiate()
	root.add_child(_duel_root)
	process_frame.connect(_check_duel_runtime, CONNECT_ONE_SHOT)


func _check_intercept() -> PackedStringArray:
	var failures: PackedStringArray = []
	var muzzle := Vector2.ZERO
	var speed := 600.0
	var stationary: float = _WeaponPolicy.intercept_error_px(muzzle, speed, Vector2(300, 0), Vector2.ZERO)
	var crossing: float = _WeaponPolicy.intercept_error_px(muzzle, speed, Vector2(300, 0), Vector2(0, 100))
	var closing: float = _WeaponPolicy.intercept_error_px(muzzle, speed, Vector2(400, 80), Vector2(-40, 20))
	print("npc_pilot_check intercept error px: stationary=%s crossing=%s closing=%s" % [stationary, crossing, closing])
	if stationary >= 1.0:
		failures.append("stationary intercept error %s px, expected < 1" % stationary)
	if crossing >= 1.0:
		failures.append("constant-velocity intercept error %s px, expected < 1" % crossing)
	if closing >= 1.0:
		failures.append("closing intercept error %s px, expected < 1" % closing)
	return failures


func _check_flee_hysteresis() -> PackedStringArray:
	var failures: PackedStringArray = []
	var enter := 0.15
	var exit_hp := 0.5
	var in_flee := false
	var sequence: Array = [
		[0.20, false],
		[0.15, false],
		[0.149, true],
		[0.16, true],
		[0.49, true],
		[0.50, false],
		[0.40, false],
		[0.14, true],
	]
	for row in sequence:
		var hp: float = row[0]
		var expect: bool = row[1]
		in_flee = _step_flee(in_flee, hp, enter, exit_hp, 0.0)
		if in_flee != expect:
			failures.append("flee hysteresis hp=%s got %s expected %s" % [hp, in_flee, expect])
	in_flee = true
	for i in 20:
		var hp := 0.149 if i % 2 == 0 else 0.151
		in_flee = _step_flee(in_flee, hp, enter, exit_hp, 0.0)
		if not in_flee:
			failures.append("flee chatter around 0.15 at step %s" % i)
			break
	# 安全计时到期可以离开，但 HP 仍低于进入线时不应立刻再进 ATTACK 抖动
	if not _Profile.should_exit_flee(0.12, exit_hp, 4.0, 4.0):
		failures.append("flee should exit after safe seconds")
	if not _Profile.should_enter_flee(0.12, enter):
		failures.append("hp 0.12 should still be below enter line")
	return failures


func _step_flee(in_flee: bool, hp: float, enter: float, exit_hp: float, safe_elapsed: float) -> bool:
	if in_flee:
		if _Profile.should_exit_flee(hp, exit_hp, 4.0, safe_elapsed):
			return false
		return true
	if _Profile.should_enter_flee(hp, enter):
		return true
	return false


func _check_weapon_ranges() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout = load("res://resource/ship/default_ship_loadout.tres")
	if loadout == null or loadout.weapons.size() < 4:
		failures.append("default_ship_loadout missing 4 weapons")
		return failures
	var expected: Array = [
		[450.0, 900.0],
		[250.0, 1400.0],
		[450.0, 900.0],
	]
	for i in expected.size():
		var def = loadout.weapons[i]
		var pair: Array = expected[i]
		if not is_equal_approx(def.preferred_range, pair[0]):
			failures.append("slot %s preferred_range %s expected %s" % [i, def.preferred_range, pair[0]])
		if not is_equal_approx(def.max_range, pair[1]):
			failures.append("slot %s max_range %s expected %s" % [i, def.max_range, pair[1]])
	if loadout.weapons[3].kind != WeaponLoadout.Kind.MELEE:
		failures.append("R kind is %s, expected MELEE" % loadout.weapons[3].kind)
	if loadout.weapons[3].damage_type != CombatDamage.Type.ENERGY:
		failures.append("R damage_type is %s, expected ENERGY" % loadout.weapons[3].damage_type)
	return failures


func _check_bold_range() -> PackedStringArray:
	var failures: PackedStringArray = []
	var profile = _Profile.new()
	profile.attack_style = _Profile.AttackStyle.BOLD
	profile.bold_range_multiplier = 0.65
	profile.minimum_safe_range = 80.0
	var preferred := 450.0
	var bold := maxf(profile.minimum_safe_range, preferred * profile.bold_range_multiplier)
	if absf(bold - 292.5) > 0.01:
		failures.append("bold desired_range %s expected 292.5" % bold)
	if _Profile.new().effective_engage_radius() != 900.0:
		failures.append("normal engage radius should stay 900")
	profile.personality = _Profile.Personality.AGGRESSIVE
	profile.engage_radius = 1200.0
	if absf(profile.effective_engage_radius() - 1800.0) > 0.01:
		failures.append("aggressive engage should expand to 1800, got %s" % profile.effective_engage_radius())
	return failures


func _check_intent_reset() -> PackedStringArray:
	var failures: PackedStringArray = []
	var intent = _Intent.new()
	if not intent.has_method("reset"):
		failures.append("NpcIntent.reset missing")
		return failures
	intent.mode = _Intent.Mode.ATTACK
	intent.move_goal = Vector2(40, -12)
	intent.desired_range = 120.0
	intent.allow_fire = true
	intent.allow_thrust = true
	intent.orbit_radius = 80.0
	intent.contour_active = true
	intent.reset()
	if intent.mode != _Intent.Mode.IDLE:
		failures.append("reset should restore IDLE mode")
	if intent.target != null:
		failures.append("reset should clear target")
	if intent.move_goal != Vector2.ZERO or intent.allow_fire or intent.allow_thrust:
		failures.append("reset should clear move/fire/thrust")
	if intent.orbit_radius != 0.0 or intent.contour_active:
		failures.append("reset should clear orbit/contour")
	return failures


func _check_perception_metrics_throttle() -> PackedStringArray:
	var failures: PackedStringArray = []
	var self_ship := SHIP_SCENE.instantiate() as Ship
	self_ship.name = "SelfShip"
	self_ship.team_id = 0
	self_ship.use_player_pilot = false
	self_ship.position = Vector2(20000, 0)
	root.add_child(self_ship)
	var close := SHIP_SCENE.instantiate() as Ship
	close.name = "CloseEnemy"
	close.team_id = 1
	close.use_player_pilot = false
	close.position = Vector2(20200, 0)
	root.add_child(close)
	var far := SHIP_SCENE.instantiate() as Ship
	far.name = "FarEnemy"
	far.team_id = 1
	far.use_player_pilot = false
	far.position = Vector2(20800, 0)
	root.add_child(far)
	var ground := root.get_tree().get_first_node_in_group("ground")
	if ground != null and ground.get("combat_roster") != null:
		ground.combat_roster.rebuild(root.get_tree())
	if self_ship.rotation_node == null:
		self_ship.rotation_node = self_ship.get_node_or_null("RotationNode") as Node2D
	var perception = _Perception.new()
	perception.setup(2.0, null)
	perception.set("_cooldown", 0.0)
	var profile = _Profile.new()
	perception.update(self_ship, profile, null, Vector2.ZERO, 0.016)
	var nearest_after_rebuild: float = perception.nearest_enemy_distance
	if nearest_after_rebuild > 250.0:
		failures.append("rebuild should see close enemy, nearest=%s" % nearest_after_rebuild)
	far.global_position = Vector2(20040, 0)
	perception.update(self_ship, profile, null, Vector2.ZERO, 0.016)
	if perception.nearest_enemy_distance < 100.0:
		failures.append("cooldown update should not rescan all enemies, nearest=%s" % perception.nearest_enemy_distance)
	far.free()
	close.free()
	self_ship.free()
	return failures


func _check_pilot_lod() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = "LodShip"
	ship.use_player_pilot = false
	ship.npc_profile = _Profile.new()
	ship.npc_profile.decision_hz = 6.0
	ship.npc_profile.engage_radius = 400.0
	ship.position = Vector2(30000, 0)
	root.add_child(ship)
	var pilot = ship.get_node_or_null("Pilot")
	if pilot == null or pilot.get_script() != _Pilot:
		failures.append("LodShip missing NpcPilot")
		ship.free()
		return failures
	if ship.rotation_node == null:
		ship.rotation_node = ship.get_node_or_null("RotationNode") as Node2D
	pilot.poll_command(ship)
	if pilot.perception == null:
		failures.append("NpcPilot missing perception after poll")
		ship.free()
		return failures
	var cooldown_after_first: float = float(pilot.perception.get("_cooldown"))
	pilot.poll_command(ship)
	var cooldown_after_second: float = float(pilot.perception.get("_cooldown"))
	if not is_equal_approx(cooldown_after_first, cooldown_after_second):
		failures.append("far NPC should skip poll_command while decision cooldown remains")
	ship.free()
	return failures


func _check_weapon_policy_fire_split() -> PackedStringArray:
	var failures: PackedStringArray = []
	var profile = _Profile.new()
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = "PolicyFireShip"
	ship.use_player_pilot = false
	ship.npc_profile = profile
	ship.team_id = 0
	ship.position = Vector2(50000, 0)
	root.add_child(ship)
	var enemy := SHIP_SCENE.instantiate() as Ship
	enemy.name = "PolicyFireEnemy"
	enemy.use_player_pilot = false
	enemy.team_id = 1
	enemy.position = Vector2(50180, 0)
	root.add_child(enemy)
	if ship.rotation_node == null:
		ship.rotation_node = ship.get_node_or_null("RotationNode") as Node2D
	if ship.rotation_node:
		ship.rotation_node.rotation = 0.0
	var policy = _WeaponPolicy.new()
	if not policy.has_method("evaluate_slots") or not policy.has_method("evaluate_fire"):
		failures.append("NpcWeaponPolicy should split evaluate_slots and evaluate_fire")
		enemy.free()
		ship.free()
		return failures
	policy.evaluate_slots(ship, profile, enemy, false)
	var slot: int = policy.primary_slot
	policy.evaluate_fire(ship, profile, enemy, false, 0.016)
	var first_fire: bool = slot >= 0 and slot < policy.fire_slots.size() and policy.fire_slots[slot]
	policy.evaluate_fire(ship, profile, enemy, false, 0.016)
	if policy.primary_slot != slot:
		failures.append("evaluate_fire changed primary_slot from %s to %s" % [slot, policy.primary_slot])
	if first_fire and not policy.fire_slots[slot]:
		failures.append("second evaluate_fire dropped trigger on slot %s" % slot)
	var pilot = ship.get_node_or_null("Pilot")
	if pilot == null or pilot.get_script() != _Pilot:
		failures.append("PolicyFireShip missing NpcPilot")
		enemy.free()
		ship.free()
		return failures
	var ground := root.get_tree().get_first_node_in_group("ground")
	if ground != null and ground.get("combat_roster") != null:
		ground.combat_roster.rebuild(root.get_tree())
	pilot.poll_command(ship)
	pilot.set("_poll_cooldown", 10.0)
	var perc_cd := 0.0
	if pilot.perception:
		pilot.perception.set("_cooldown", 10.0)
		perc_cd = float(pilot.perception.get("_cooldown"))
	for i in 4:
		pilot.command.fire_slots[i] = true
	pilot.poll_command(ship)
	if pilot.perception and not is_equal_approx(float(pilot.perception.get("_cooldown")), perc_cd):
		failures.append("combat fire update should skip perception rebuild")
	if float(pilot.get("_poll_cooldown")) < 1.0:
		failures.append("combat fire update should keep decision cooldown, got %s" % pilot.get("_poll_cooldown"))
	enemy.free()
	ship.free()
	return failures


func _check_hit_react_throttle() -> PackedStringArray:
	var failures: PackedStringArray = []
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = "HitReactShip"
	ship.use_player_pilot = false
	ship.npc_profile = _Profile.new()
	ship.npc_profile.decision_hz = 6.0
	ship.position = Vector2(40000, 0)
	root.add_child(ship)
	var pilot = ship.get_node_or_null("Pilot")
	if pilot == null or pilot.get_script() != _Pilot:
		failures.append("HitReactShip missing NpcPilot")
		ship.free()
		return failures
	if ship.rotation_node == null:
		ship.rotation_node = ship.get_node_or_null("RotationNode") as Node2D
	pilot.poll_command(ship)
	pilot.set("full_poll_count", 0)
	pilot.set("_poll_cooldown", 10.0)
	pilot.set("_hit_react_left", 0.0)
	ship.took_hit.emit()
	if float(pilot.get("_poll_cooldown")) > 0.001:
		failures.append("took_hit should zero decision cooldown, got %s" % pilot.get("_poll_cooldown"))
	if float(pilot.get("_hit_react_left")) < 0.09:
		failures.append("took_hit should arm 0.1s react interval, got %s" % pilot.get("_hit_react_left"))
	var armed: float = float(pilot.get("_poll_cooldown"))
	ship.took_hit.emit()
	if not is_equal_approx(float(pilot.get("_poll_cooldown")), armed):
		failures.append("second hit inside react interval should not retrigger")
	pilot.poll_command(ship)
	if int(pilot.get("full_poll_count")) < 1:
		failures.append("armed hit should cause one full poll")
	pilot.set("full_poll_count", 0)
	pilot.set("_poll_cooldown", 10.0)
	pilot.set("_hit_react_left", 0.0)
	var triggers := 0
	var elapsed := 0.0
	var dt := 0.016
	while elapsed < 0.3:
		ship.took_hit.emit()
		if float(pilot.get("_poll_cooldown")) < 0.001:
			triggers += 1
			pilot.set("_poll_cooldown", 10.0)
		pilot.set("_hit_react_left", maxf(0.0, float(pilot.get("_hit_react_left")) - dt))
		elapsed += dt
	print("npc_pilot_check hit-react triggers over 0.3s dt=0.016: %s" % triggers)
	if triggers > 4:
		failures.append("continuous hits should full-poll at most 4 times in 0.3s, got %s" % triggers)
	if triggers < 1:
		failures.append("continuous hits should still full-poll at least once")
	ship.free()
	return failures


func _check_freed_ship_refs() -> PackedStringArray:
	var failures: PackedStringArray = []
	var protectee := SHIP_SCENE.instantiate() as Ship
	protectee.name = "FreedProtectee"
	root.add_child(protectee)
	var guard := SHIP_SCENE.instantiate() as Ship
	guard.name = "GuardAfterFree"
	root.add_child(guard)
	var profile = _Profile.new()
	profile.duty = _Profile.Duty.GUARD
	var npc = _Pilot.new()
	npc.set_guard_target(protectee)
	protectee.free()
	if npc.live_guard_target() != null or npc.guard_target != null:
		failures.append("guard_target should be cleared after protectee is freed")
	var perception = npc.perception
	if perception == null:
		perception = _Perception.new()
		perception.setup(6.0, null)
	var enemy := SHIP_SCENE.instantiate() as Ship
	enemy.name = "FreedEnemy"
	enemy.team_id = 1
	root.add_child(enemy)
	perception.primary_target = enemy
	perception.enemies.append(enemy)
	perception._built = true
	perception._cooldown = 99.0
	var dangling_enemy = enemy
	enemy.free()
	perception.update(guard, profile, dangling_enemy, guard.global_position, 0.016)
	if perception.primary_target != null:
		failures.append("primary_target should be cleared after enemy is freed")
	var dangling_host := SHIP_SCENE.instantiate() as Ship
	root.add_child(dangling_host)
	var dangling = dangling_host
	dangling_host.free()
	perception.update(guard, profile, dangling, guard.global_position, 0.016)
	npc.free()
	guard.free()
	print("npc_pilot_check freed ship refs: OK")
	return failures


func _check_hp_apply() -> PackedStringArray:
	var failures: PackedStringArray = []
	var duel_lo = load("res://resource/ship/npc_ai_duel_loadout.tres")
	if duel_lo == null or duel_lo.hp_max != DUEL_HP:
		failures.append(
			"npc_ai_duel_loadout hp_max=%s, expected %s"
			% [duel_lo.hp_max if duel_lo else "null", DUEL_HP]
		)
	var default_ship := SHIP_SCENE.instantiate() as Ship
	root.add_child(default_ship)
	print("npc_pilot_check default ship HP: %s/%s slots=%s" % [
		default_ship.hp, default_ship.hp_max, default_ship.weapon_slots.size()
	])
	if default_ship.weapon_slots.size() < 4:
		failures.append("default ship _ready did not apply weapons during hp probe")
	if default_ship.hp != 3000 or default_ship.hp_max != 3000:
		failures.append(
			"default ship HP %s/%s, expected 3000/3000 from default_ship_loadout"
			% [default_ship.hp, default_ship.hp_max]
		)
	default_ship.free()

	var duel_ship := SHIP_SCENE.instantiate() as Ship
	duel_ship.loadout = duel_lo
	root.add_child(duel_ship)
	print("npc_pilot_check duel loadout ship HP: %s/%s" % [duel_ship.hp, duel_ship.hp_max])
	if duel_ship.hp != DUEL_HP or duel_ship.hp_max != DUEL_HP:
		failures.append(
			"duel loadout ship HP %s/%s, expected %s/%s from npc_ai_duel_loadout"
			% [duel_ship.hp, duel_ship.hp_max, DUEL_HP, DUEL_HP]
		)
	duel_ship.free()
	return failures


func _check_duel_runtime() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_perception_metrics_throttle())
	# 这三项直接检查旧后端私有缓存；场景驾驶员沿用用户选择的后端，原生另有同输入差分。
	var requested_backend := OS.get_environment("COMBAT_NPC_BACKEND")
	OS.set_environment("COMBAT_NPC_BACKEND", "script")
	failures.append_array(_check_pilot_lod())
	failures.append_array(_check_weapon_policy_fire_split())
	failures.append_array(_check_hit_react_throttle())
	OS.set_environment("COMBAT_NPC_BACKEND", requested_backend)
	failures.append_array(_check_freed_ship_refs())
	var team0_normal := 0
	var team1_aggro := 0
	var player_pilots := 0
	var duel_lo = load("res://resource/ship/npc_ai_duel_loadout.tres")
	for node in root.get_tree().get_nodes_in_group("plane"):
		if not (node is Ship):
			continue
		if _duel_root != null and not _duel_root.is_ancestor_of(node):
			continue
		var ship: Ship = node
		print("npc_pilot_check duel HP %s: %s/%s loadout.hp_max=%s" % [
			ship.name,
			ship.hp,
			ship.hp_max,
			ship.loadout.hp_max if ship.loadout else "null",
		])
		if ship.hp != DUEL_HP or ship.hp_max != DUEL_HP:
			failures.append(
				"duel ship %s spawned hp=%s/%s, expected %s/%s from npc_ai_duel_loadout"
				% [ship.name, ship.hp, ship.hp_max, DUEL_HP, DUEL_HP]
			)
		if duel_lo != null and ship.loadout != duel_lo:
			failures.append("duel ship %s should use npc_ai_duel_loadout" % ship.name)
		if ship.use_player_pilot:
			player_pilots += 1
		if ship.team_id == 0 and ship.npc_profile != null and ship.npc_profile.personality == _Profile.Personality.NORMAL:
			team0_normal += 1
		if ship.team_id == 1 and ship.npc_profile != null and ship.npc_profile.attack_style == _Profile.AttackStyle.BOLD:
			team1_aggro += 1
	if team0_normal != 1:
		failures.append("duel scene expected 1 team0 NORMAL, got %s" % team0_normal)
	if team1_aggro != 3:
		failures.append("duel scene expected 3 team1 BOLD aggressive, got %s" % team1_aggro)
	if player_pilots != 0:
		failures.append("duel scene should not use player pilots, got %s" % player_pilots)
	failures.append_array(_check_hp_apply())
	_scene_failures = failures
	process_frame.connect(_sample_steering, CONNECT_ONE_SHOT)


func _sample_steering() -> void:
	if _warmup_left > 0:
		_warmup_left -= 1
		_record_aim(false)
		process_frame.connect(_sample_steering, CONNECT_ONE_SHOT)
		return
	_record_aim(true)
	_sample_left -= 1
	if _sample_left > 0:
		process_frame.connect(_sample_steering, CONNECT_ONE_SHOT)
		return
	var failures := _scene_failures
	var mean := _aim_sum_deg / float(maxi(_aim_samples, 1))
	var flip_ratio := float(_aim_flips) / float(maxi(_aim_samples, 1))
	var reversal_ratio := float(_aim_reversals) / float(maxi(_aim_samples, 1))
	var thrust_on_ratio := float(_thrust_on_samples) / float(maxi(_aim_samples, 1))
	var mean_speed := _speed_sum / float(maxi(_speed_n, 1))
	print(
		"npc_pilot_check aim jitter: samples=%s mean_ddeg=%.2f max_ddeg=%.2f flips>40=%s reversals=%.3f thrust_flips=%s thrust_on=%.3f mean_speed=%.1f max_moved=%.1f"
		% [_aim_samples, mean, _aim_max_deg, _aim_flips, reversal_ratio, _thrust_flips, thrust_on_ratio, mean_speed, _max_moved]
	)
	# 玩家鼠标是平滑的；每帧独立噪声会让机头左右对打，模式切换会 180° 甩头。
	if _aim_max_deg > 85.0:
		failures.append("max frame-to-frame facing change %.2f deg, expected <= 85" % _aim_max_deg)
	if reversal_ratio > 0.33:
		failures.append("facing delta reversed on %.1f%% of samples, expected <= 33%%" % (reversal_ratio * 100.0))
	if flip_ratio > 0.08:
		failures.append("facing flips >40deg on %.1f%% of samples, expected <= 8%%" % (flip_ratio * 100.0))
	if _thrust_flips > 36:
		failures.append("thrust on/off flipped %s times in 120 frames, expected <= 36" % _thrust_flips)
	if _max_moved < 24.0:
		failures.append("ships barely moved (max %.1f px); steering should still fly" % _max_moved)
	if thrust_on_ratio < 0.05:
		failures.append("thrust held on %.1f%% of samples, expected some flying" % (thrust_on_ratio * 100.0))
	_finish(failures)


func _record_aim(count: bool) -> void:
	if _duel_root == null:
		return
	for node in root.get_tree().get_nodes_in_group("plane"):
		if not (node is Ship) or not _duel_root.is_ancestor_of(node):
			continue
		var ship: Ship = node
		var pilot := ship.get_node_or_null("Pilot")
		if pilot == null or not ("command" in pilot):
			continue
		var cmd: ShipCommand = pilot.command
		# 玩家看见的是船体朝向，不是未限速的 command.aim。
		var facing: Vector2 = ship.facing_direction()
		var id := ship.get_instance_id()
		if count and _aim_prev.has(id):
			var prev: Vector2 = _aim_prev[id]
			if prev.length_squared() > 0.0001 and facing.length_squared() > 0.0001:
				var dsigned := rad_to_deg(prev.angle_to(facing))
				var ddeg := absf(dsigned)
				_aim_samples += 1
				_aim_sum_deg += ddeg
				if ddeg > _aim_max_deg:
					_aim_max_deg = ddeg
				if ddeg > 40.0:
					_aim_flips += 1
				if _aim_dprev.has(id):
					var prev_d: float = _aim_dprev[id]
					if absf(dsigned) > 0.45 and absf(prev_d) > 0.45 and signf(dsigned) != signf(prev_d):
						_aim_reversals += 1
				_aim_dprev[id] = dsigned
			var was_thrust: bool = bool(_thrust_prev.get(id, cmd.thrusting))
			if was_thrust != cmd.thrusting:
				_thrust_flips += 1
			if cmd.thrusting:
				_thrust_on_samples += 1
			_speed_sum += ship.velocity.length()
			_speed_n += 1
		_aim_prev[id] = facing
		_thrust_prev[id] = cmd.thrusting
		if not _pos_start.has(id):
			_pos_start[id] = ship.global_position
		else:
			_max_moved = maxf(_max_moved, ship.global_position.distance_to(_pos_start[id]))


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("npc_pilot_check: OK")
		finish_check(0)
	else:
		for line in failures:
			push_error("npc_pilot_check: " + line)
		finish_check(1)
