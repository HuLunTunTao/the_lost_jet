extends SceneTree

## Headless：FleetSpawner 不依赖 Showcase，能刷初始舰和增援波。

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
	_finish()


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


func _finish() -> void:
	if _failures.is_empty():
		print("fleet_spawner_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("fleet_spawner_check: " + line)
		quit(1)
