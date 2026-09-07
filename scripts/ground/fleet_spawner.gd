class_name FleetSpawner
extends Node2D

## 按阵营刷初始舰和增援波。挂到 Ground 下，把船丢进 spawn_parent（默认兄弟 Arena）。

signal ship_spawned(ship: Ship, is_cruiser: bool, is_wave: bool)
signal wave_spawned(team: int, wave_index: int, count: int)

const _Rng := preload("res://scripts/debug/sim_rng.gd")

@export var fighter_scene: PackedScene = preload("res://scene/entity/ship/ship.tscn")
@export var cruiser_scene: PackedScene = preload("res://scene/entity/ship/battlecruiser_ship.tscn")
@export var fighter_profile: NpcProfile
@export var guard_profile: NpcProfile
@export var spawn_parent_path: NodePath = NodePath("../Arena")
@export var team_count: int = 3
@export var home_radius: float = 1680.0
@export var initial_fighters: int = 22
@export var initial_cruisers: int = 2
@export var guards_per_team: int = 4
@export var fighter_hp: int = 12000
@export var cruiser_hp: int = 18000
@export var team_tints: Array[Color] = [
	Color(0.55, 0.78, 1.0, 1.0),
	Color(1.0, 0.42, 0.42, 1.0),
	Color(0.32, 1.0, 0.48, 1.0),
]
@export var blue_frames: SpriteFrames
@export var red_frames: SpriteFrames
@export var reinforcing: bool = true:
	set(value):
		reinforcing = value
		_sync_process()
@export var wave_min: int = 5
@export var wave_max: int = 10
@export var wave_interval: float = 20.0
@export var wave_first_delay: float = 12.0
@export var wave_team_stagger: float = 5.0
@export var spawn_initial_on_ready: bool = false

var spawned_ships: int = 0
var wave_ships: int = 0
var wave_index: Array[int] = []

var _wave_acc: Array[float] = []
var _serial: int = 0


func _ready() -> void:
	_ensure_team_slots()
	_sync_process()
	if spawn_initial_on_ready:
		spawn_initial()


func _process(delta: float) -> void:
	if reinforcing:
		tick_waves(delta)


func spawn_host() -> Node:
	if not spawn_parent_path.is_empty():
		var found := get_node_or_null(spawn_parent_path)
		if found:
			return found
	return get_parent()


func team_home(team: int) -> Vector2:
	var n := maxi(team_count, 1)
	return Vector2.from_angle(-PI * 0.5 + TAU * float(team) / float(n)) * home_radius


func spawn_initial() -> void:
	_ensure_team_slots()
	for team in team_count:
		_spawn_team_fleet(team)


func tick_waves(delta: float) -> void:
	if not reinforcing:
		return
	_ensure_team_slots()
	for team in team_count:
		_wave_acc[team] += delta
		var due := wave_first_delay + float(team) * wave_team_stagger
		if wave_index[team] > 0:
			due = wave_interval
		if _wave_acc[team] < due:
			continue
		_wave_acc[team] = 0.0
		wave_index[team] += 1
		spawn_wave(team)


func spawn_wave(team: int) -> int:
	var rng := _Rng.stream("wave")
	var count := rng.randi_range(wave_min, wave_max)
	var home := team_home(team)
	var inward := -home.normalized() if home.length_squared() > 0.0001 else Vector2.DOWN
	var side := inward.rotated(PI * 0.5)
	var cruisers := 1 if count >= 8 and (rng.randi() % 3) == 0 else 0
	for i in count:
		_serial += 1
		var is_cruiser := i < cruisers
		var ring := 640.0 + float(i % 5) * 55.0
		var pos := home + inward.rotated(float(i) * 0.41) * ring + side * float((i % 3) - 1) * 40.0
		var ship_name := "T%d-W%d-%s-%d" % [
			team, wave_index[team], "Cruiser" if is_cruiser else "Fighter", _serial
		]
		spawn_ship(ship_name, team, fighter_profile, pos, NodePath(), is_cruiser, true)
		wave_ships += 1
	wave_spawned.emit(team, wave_index[team], count)
	return count


func spawn_ship(
		ship_name: String,
		team: int,
		profile: NpcProfile,
		pos: Vector2,
		guard_path: NodePath,
		is_cruiser: bool,
		is_wave: bool = false
	) -> Ship:
	var packed := cruiser_scene if is_cruiser else fighter_scene
	if packed == null:
		return null
	var ship := packed.instantiate() as Ship
	if ship == null:
		return null
	var host := spawn_host()
	if host == null:
		ship.free()
		return null
	ship.name = ship_name
	ship.team_id = team
	ship.position = pos
	ship.npc_profile = profile
	ship.guard_target_path = guard_path
	ship.use_player_pilot = false
	if team >= 0 and team < team_tints.size():
		ship.hull_tint = team_tints[team]
	if not is_cruiser:
		if team == 1 and red_frames:
			ship.player_frames = red_frames
			ship.npc_frames = red_frames
		elif blue_frames:
			ship.player_frames = blue_frames
			ship.npc_frames = blue_frames
	_apply_hp(ship, is_cruiser)
	host.add_child(ship)
	var rot := ship.get_node_or_null("RotationNode") as Node2D
	var home := team_home(team)
	if rot and home.length_squared() > 0.0001:
		rot.rotation = (-home).angle()
	spawned_ships += 1
	ship_spawned.emit(ship, is_cruiser, is_wave)
	return ship


func stations_of(team: int) -> Array[SpaceStation]:
	var list: Array[SpaceStation] = []
	var host := spawn_host()
	if host == null:
		return list
	for child in host.get_children():
		if child is SpaceStation and (child as SpaceStation).team_id == team:
			list.append(child as SpaceStation)
	return list


func _spawn_team_fleet(team: int) -> void:
	var stations := stations_of(team)
	var home := team_home(team)
	var inward := -home.normalized() if home.length_squared() > 0.0001 else Vector2.DOWN
	var side := inward.rotated(PI * 0.5)
	for i in initial_cruisers:
		var pos := home + inward * 280.0 + side * (float(i) - 0.5) * 220.0
		spawn_ship(
			"T%d-Cruiser-%d" % [team, i], team, fighter_profile, pos, NodePath(), true, false
		)
	for i in initial_fighters:
		var station: SpaceStation = stations[i % stations.size()] if not stations.is_empty() else null
		var guard := i < guards_per_team and station != null
		var profile := guard_profile if guard else fighter_profile
		var pos: Vector2
		var guard_path := NodePath()
		if guard:
			var along := Vector2.UP.rotated(float(i) * 0.7)
			pos = station.position + along * 340.0
			guard_path = station.get_path()
		else:
			var lane := (float(i) - float(initial_fighters - 1) * 0.5)
			pos = home + inward * 520.0 + side * lane * 70.0
		spawn_ship(
			"T%d-Fighter-%d" % [team, i], team, profile, pos, guard_path, false, false
		)


func _apply_hp(ship: Ship, is_cruiser: bool) -> void:
	var hp := cruiser_hp if is_cruiser else fighter_hp
	if hp <= 0:
		return
	if ship.loadout:
		ship.loadout = ship.loadout.duplicate()
	else:
		ship.loadout = ShipLoadout.make_default()
	ship.loadout.hp_max = hp


func _ensure_team_slots() -> void:
	var n := maxi(team_count, 0)
	while wave_index.size() < n:
		wave_index.append(0)
		_wave_acc.append(0.0)
	if wave_index.size() > n:
		wave_index.resize(n)
		_wave_acc.resize(n)


func _sync_process() -> void:
	set_process(reinforcing and is_inside_tree())
