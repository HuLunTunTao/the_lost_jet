extends SceneTree

## Headless：拦截解误差 < 1px；flee 双阈值滞回无抖动。
## preload 避免依赖尚未写入的 global class cache。

const _Profile := preload("res://scripts/entity/ship/npc/npc_profile.gd")
const _WeaponPolicy := preload("res://scripts/entity/ship/npc/npc_weapon_policy.gd")


var _duel_root: Node


func _initialize() -> void:
	var failures: PackedStringArray = []
	failures.append_array(_check_intercept())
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
		[250.0, 600.0],
		[450.0, 900.0],
		[650.0, 1100.0],
	]
	for i in 4:
		var def = loadout.weapons[i]
		var pair: Array = expected[i]
		if not is_equal_approx(def.preferred_range, pair[0]):
			failures.append("slot %s preferred_range %s expected %s" % [i, def.preferred_range, pair[0]])
		if not is_equal_approx(def.max_range, pair[1]):
			failures.append("slot %s max_range %s expected %s" % [i, def.max_range, pair[1]])
	if loadout.weapons[3].bullet_speed < 800:
		failures.append("R bullet_speed %s, expected sniper-ish >= 800" % loadout.weapons[3].bullet_speed)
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


func _check_duel_runtime() -> void:
	var failures: PackedStringArray = []
	var team0_normal := 0
	var team1_aggro := 0
	var player_pilots := 0
	for node in root.get_tree().get_nodes_in_group("plane"):
		if not (node is Ship):
			continue
		if _duel_root != null and not _duel_root.is_ancestor_of(node):
			continue
		var ship: Ship = node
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
	_finish(failures)


func _finish(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("npc_pilot_check: OK")
		quit(0)
	else:
		for line in failures:
			push_error("npc_pilot_check: " + line)
		quit(1)
