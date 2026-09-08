extends SceneTree

## Headless：FleetSpawner 不依赖 Showcase，能刷初始舰、波次增援与 REPLACE 原地补员。

const _Spawner := preload("res://scripts/ground/fleet_spawner.gd")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")

var _failures: PackedStringArray = []


func _initialize() -> void:
	var host := Node2D.new()
	host.name = "Arena"
	root.add_child(host)
	var spawner = _Spawner.new()
	spawner.name = "FleetSpawner"
	spawner.spawn_parent_path = NodePath("../Arena")
	spawner.team_count = 2
	spawner.initial_fighters = 2
	spawner.initial_cruisers = 1
	spawner.guards_per_team = 0
	spawner.fighter_hp = 200
	spawner.cruiser_hp = 400
	spawner.fighter_profile = AGGRESSIVE
	spawner.guard_profile = AGGRESSIVE
	spawner.reinforcing = false
	spawner.wave_min = 5
	spawner.wave_max = 5
	spawner.wave_first_delay = 0.0
	spawner.wave_interval = 0.01
	spawner.wave_team_stagger = 0.0
	root.add_child(spawner)
	process_frame.connect(_after_ready.bind(spawner, host), CONNECT_ONE_SHOT)


func _after_ready(spawner, host: Node2D) -> void:
	_failures.append_array(_check_spawner(spawner, host))
	spawner.free()
	host.free()
	_run_replace_check.call_deferred()


func _check_spawner(spawner, host: Node2D) -> PackedStringArray:
	var failures: PackedStringArray = []
	spawner.spawn_initial()
	var expected: int = (int(spawner.initial_fighters) + int(spawner.initial_cruisers)) * int(spawner.team_count)
	if int(spawner.spawned_ships) != expected:
		failures.append("initial spawned %s expected %s" % [spawner.spawned_ships, expected])
	var fighters := 0
	var cruisers := 0
	for child in host.get_children():
		if child is BattlecruiserShip:
			cruisers += 1
		elif child is Ship:
			fighters += 1
	if fighters != spawner.initial_fighters * spawner.team_count:
		failures.append("fighters %s expected %s" % [fighters, spawner.initial_fighters * spawner.team_count])
	if cruisers != spawner.initial_cruisers * spawner.team_count:
		failures.append("cruisers %s expected %s" % [cruisers, spawner.initial_cruisers * spawner.team_count])
	var hp_ok := false
	for child in host.get_children():
		if child is Ship and not (child is BattlecruiserShip) and (child as Ship).hp_max == 200:
			hp_ok = true
			break
	if not hp_ok:
		failures.append("fighter hp_max should follow fighter_hp")
	spawner.tick_waves(0.02)
	if int(spawner.wave_ships) != 0:
		failures.append("waves should not fire while reinforcing is off")
	spawner.reinforcing = true
	spawner.tick_waves(0.02)
	if int(spawner.wave_ships) != spawner.wave_min * spawner.team_count:
		failures.append("wave ships %s expected %s" % [spawner.wave_ships, spawner.wave_min * spawner.team_count])
	if int(spawner.wave_index[0]) != 1:
		failures.append("wave index should advance")
	return failures


func _run_replace_check() -> void:
	await _check_replace_mode()
	_finish()


func _check_replace_mode() -> void:
	var host := Node2D.new()
	host.name = "ReplaceArena"
	root.add_child(host)
	var spawner = _Spawner.new()
	spawner.name = "ReplaceSpawner"
	spawner.spawn_parent_path = NodePath("../ReplaceArena")
	spawner.team_count = 1
	spawner.initial_fighters = 1
	spawner.initial_cruisers = 0
	spawner.guards_per_team = 0
	spawner.fighter_hp = 200
	spawner.fighter_profile = AGGRESSIVE
	spawner.reinforcing = true
	spawner.reinforcement_mode = _Spawner.ReinforcementMode.REPLACE
	spawner.replace_delay_sec = 0.05
	root.add_child(spawner)
	spawner.spawn_initial()
	if host.get_child_count() != 1:
		_failures.append("replace setup should spawn 1 ship, got %d" % host.get_child_count())
		spawner.free()
		host.free()
		return
	var ship := host.get_child(0) as Ship
	var pos := ship.global_position
	var spawned_before := int(spawner.spawned_ships)
	ship.hit(99999)
	for _i in 8:
		await process_frame
	if host.get_child_count() != 1:
		_failures.append("replace mode should keep 1 live ship, got %d" % host.get_child_count())
	if int(spawner.wave_ships) != 0:
		_failures.append("replace mode should not spawn wave ships")
	if int(spawner.spawned_ships) <= spawned_before:
		_failures.append("replace mode should increment spawned_ships after respawn")
	var replacement := host.get_child(0) as Ship
	if replacement.global_position.distance_to(pos) > 1.0:
		_failures.append("replacement should spawn at death position")
	spawner.tick_waves(1.0)
	if int(spawner.wave_ships) != 0:
		_failures.append("replace mode tick_waves should stay idle")
	spawner.free()
	host.free()


func _finish() -> void:
	if _failures.is_empty():
		print("fleet_spawner_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("fleet_spawner_check: " + line)
		quit(1)
