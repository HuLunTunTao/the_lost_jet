extends "res://scripts/test/automated_check_tree.gd"

## Headless：拦截解误差 < 1px；flee 双阈值滞回无抖动。
## preload 避免依赖尚未写入的 global class cache。

const _Assert := preload("res://scripts/test/check_assert.gd")

const _Profile := preload("res://scripts/entity/ship/npc/npc_profile.gd")
const _Pilot := preload("res://scripts/entity/ship/npc/npc_pilot.gd")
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
	failures.append_array(_check_flee_hysteresis())
	failures.append_array(_check_weapon_ranges())
	failures.append_array(_check_bold_range())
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
		_Assert.keep(not (in_flee != expect), "flee hysteresis hp=%s got %s expected %s" % [hp, in_flee, expect], failures)
	in_flee = true
	for i in 20:
		var hp := 0.149 if i % 2 == 0 else 0.151
		in_flee = _step_flee(in_flee, hp, enter, exit_hp, 0.0)
		if not in_flee:
			failures.append("flee chatter around 0.15 at step %s" % i)
			break
	# 安全计时到期可以离开，但 HP 仍低于进入线时不应立刻再进 ATTACK 抖动
	_Assert.keep(_Profile.should_exit_flee(0.12, exit_hp, 4.0, 4.0), "flee should exit after safe seconds", failures)
	_Assert.keep(_Profile.should_enter_flee(0.12, enter), "hp 0.12 should still be below enter line", failures)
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
		_Assert.keep(is_equal_approx(def.preferred_range, pair[0]), "slot %s preferred_range %s expected %s" % [i, def.preferred_range, pair[0]], failures)
		_Assert.keep(is_equal_approx(def.max_range, pair[1]), "slot %s max_range %s expected %s" % [i, def.max_range, pair[1]], failures)
	_Assert.keep(not (loadout.weapons[3].kind != WeaponLoadout.Kind.MELEE), "R kind is %s, expected MELEE" % loadout.weapons[3].kind, failures)
	_Assert.keep(not (loadout.weapons[3].damage_type != CombatDamage.Type.ENERGY), "R damage_type is %s, expected ENERGY" % loadout.weapons[3].damage_type, failures)
	return failures


func _check_bold_range() -> PackedStringArray:
	var failures: PackedStringArray = []
	var profile = _Profile.new()
	profile.attack_style = _Profile.AttackStyle.BOLD
	profile.bold_range_multiplier = 0.65
	profile.minimum_safe_range = 80.0
	var preferred := 450.0
	var bold := maxf(profile.minimum_safe_range, preferred * profile.bold_range_multiplier)
	_Assert.keep(not (absf(bold - 292.5) > 0.01), "bold desired_range %s expected 292.5" % bold, failures)
	_Assert.keep(not (_Profile.new().effective_engage_radius() != 900.0), "normal engage radius should stay 900", failures)
	profile.personality = _Profile.Personality.AGGRESSIVE
	profile.engage_radius = 1200.0
	_Assert.keep(not (absf(profile.effective_engage_radius() - 1800.0) > 0.01), "aggressive engage should expand to 1800, got %s" % profile.effective_engage_radius(), failures)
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
	_Assert.keep(not (npc.live_guard_target() != null or npc.guard_target != null), "guard_target should be cleared after protectee is freed", failures)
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
	_Assert.keep(not (default_ship.weapon_slots.size() < 4), "default ship _ready did not apply weapons during hp probe", failures)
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
		_Assert.keep(not (duel_lo != null and ship.loadout != duel_lo), "duel ship %s should use npc_ai_duel_loadout" % ship.name, failures)
		if ship.use_player_pilot:
			player_pilots += 1
		if ship.team_id == 0 and ship.npc_profile != null and ship.npc_profile.personality == _Profile.Personality.NORMAL:
			team0_normal += 1
		if ship.team_id == 1 and ship.npc_profile != null and ship.npc_profile.attack_style == _Profile.AttackStyle.BOLD:
			team1_aggro += 1
	_Assert.keep(not (team0_normal != 1), "duel scene expected 1 team0 NORMAL, got %s" % team0_normal, failures)
	_Assert.keep(not (team1_aggro != 3), "duel scene expected 3 team1 BOLD aggressive, got %s" % team1_aggro, failures)
	_Assert.keep(not (player_pilots != 0), "duel scene should not use player pilots, got %s" % player_pilots, failures)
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
	_Assert.keep(not (_aim_max_deg > 85.0), "max frame-to-frame facing change %.2f deg, expected <= 85" % _aim_max_deg, failures)
	_Assert.keep(not (reversal_ratio > 0.33), "facing delta reversed on %.1f%% of samples, expected <= 33%%" % (reversal_ratio * 100.0), failures)
	_Assert.keep(not (flip_ratio > 0.08), "facing flips >40deg on %.1f%% of samples, expected <= 8%%" % (flip_ratio * 100.0), failures)
	_Assert.keep(not (_thrust_flips > 36), "thrust on/off flipped %s times in 120 frames, expected <= 36" % _thrust_flips, failures)
	_Assert.keep(not (_max_moved < 24.0), "ships barely moved (max %.1f px); steering should still fly" % _max_moved, failures)
	_Assert.keep(not (thrust_on_ratio < 0.05), "thrust held on %.1f%% of samples, expected some flying" % (thrust_on_ratio * 100.0), failures)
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
