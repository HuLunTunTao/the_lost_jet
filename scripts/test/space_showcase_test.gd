extends Ground

## 综合验收：三阵营持续混战、多座可全量恢复的太空站、远景行星/恒星。
## 无玩家机，只用 ObserverCamera。日志打控制台并写入 user://space_showcase.log。

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const CRUISER_SCENE: PackedScene = preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const STATION_SCENE: PackedScene = preload("res://scene/entity/building/space_station.tscn")
const GUARD: NpcProfile = preload("res://resource/ship/npc/guard.tres")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const BLUE_FRAMES: SpriteFrames = preload("res://resource/double_plane_sprite_frame/blue_plane_sprite_frame.tres")
const RED_FRAMES: SpriteFrames = preload("res://resource/double_plane_sprite_frame/red_plane_sprite_frame.tres")
const TURRET_SCENE: PackedScene = preload("res://scene/entity/building/station_turret.tscn")

const TEAM_COUNT := 3
const TEAM_NAMES: PackedStringArray = ["T0-blue", "T1-red", "T2-green"]
const TEAM_TINTS: Array[Color] = [
	Color(0.55, 0.78, 1.0, 1.0),
	Color(1.0, 0.42, 0.42, 1.0),
	Color(0.32, 1.0, 0.48, 1.0),
]
const HOME_RADIUS := 1680.0
const FIGHTER_HP := 12000
const CRUISER_HP := 18000
const STATION_HP := 4000
# 72 艘初始舰让 Showcase 开场就越过 CombatRoster 的空间索引阈值，
# 同时保留足够余量给增援，不把场景直接推到极限压力档。
const INITIAL_FIGHTERS := 22
const INITIAL_CRUISERS := 2
const STATIONS_PER_TEAM := 2
const WAVE_MIN := 5
const WAVE_MAX := 10
const WAVE_INTERVAL := 20.0
const WAVE_FIRST_DELAY := 12.0
const WAVE_TEAM_STAGGER := 5.0
const STATION_RESTORE_EVERY := 40.0
const CENSUS_INTERVAL := 5.0
const STATUS_INTERVAL := 0.35
const FPS_INTERVAL := 0.2
const HIT_LOG_DAMAGE := 80
const HIT_QUIET := 0.3
const HP_BAND := 20
const LOG_PATH := "user://space_showcase.log"
const _Rng := preload("res://scripts/debug/sim_rng.gd")
const _Fx := preload("res://scripts/vfx/explosion_fx.gd")

@onready var _bg: ColorRect = $BackgroundLayer/SpaceBackground
@onready var _observer: Camera2D = $ObserverCamera
@onready var _arena: Node2D = $Arena
@onready var _status_label: Label = $StatusLayer/Hint
@onready var _fps_label: Label = $StatusLayer/FpsLabel

var _bg_mat: ShaderMaterial
var _extra_npcs: int = 0
var _fight_profile: NpcProfile
var _guard_profile: NpcProfile
var _log_file: FileAccess
var _started_usec: int = 0
var _serial: int = 0
var _wave_index: Array[int] = [0, 0, 0]
var _wave_acc: Array[float] = [0.0, 0.0, 0.0]
var _restore_acc: float = 0.0
var _census_acc: float = 0.0
var _status_acc: float = 0.0
var _fps_acc: float = 0.0
var _fps_band: int = -1
var _reinforcing := true
var _stations_enabled := true
var _last_status := ""
var _last_hp: Dictionary = {}
var _last_band: Dictionary = {}
var _last_hit_log_at: Dictionary = {}
var _spawned_at: Dictionary = {}
var _spawned_ships: int = 0
var _spawned_stations: int = 0
var _dead_ships: int = 0
var _wave_ships: int = 0
var _restore_count: int = 0
var _isolate_applied: Dictionary = {}
var _log_path: String = LOG_PATH


func _ready() -> void:
	player_path = NodePath()
	super._ready()
	_started_usec = Time.get_ticks_usec()
	_open_log()
	if player_hud is CanvasItem:
		(player_hud as CanvasItem).visible = false
	if _bg:
		if _bg.has_method("shader_material"):
			_bg_mat = _bg.call("shader_material") as ShaderMaterial
		elif _bg.material is ShaderMaterial:
			_bg_mat = _bg.material as ShaderMaterial
	if _observer:
		_observer.make_current()
	_fight_profile = _make_roamer_profile()
	_guard_profile = _make_guard_profile()
	_log(
		"START teams=%d stations/team=%d fighters=%d cruisers=%d wave=%d-%d restore=%.0fs"
		% [
			TEAM_COUNT, STATIONS_PER_TEAM, INITIAL_FIGHTERS, INITIAL_CRUISERS,
			WAVE_MIN, WAVE_MAX, STATION_RESTORE_EVERY
		]
	)
	_spawn_stations()
	_spawn_fleets()
	_apply_parallax()
	_log("READY ships=%d stations=%d" % [_spawned_ships, _spawned_stations])
	_log_census("SPAWN")
	_refresh_status()


func _process(delta: float) -> void:
	super._process(delta)
	_refresh_fps(delta)
	_apply_parallax()
	if _reinforcing:
		_tick_waves(delta)
	if _stations_enabled:
		_restore_acc += delta
		if _restore_acc >= STATION_RESTORE_EVERY:
			_restore_acc = 0.0
			_restore_all_stations()
	_census_acc += delta
	if _census_acc >= CENSUS_INTERVAL:
		_census_acc = 0.0
		_log_census("TICK")
	_status_acc += delta
	if _status_acc >= STATUS_INTERVAL:
		_status_acc = 0.0
		_refresh_status()


func _exit_tree() -> void:
	Weapon.block_laser_and_melee = false
	if _log_file:
		_log("EXIT ships_spawned=%d wave_ships=%d dead=%d restores=%d" % [
			_spawned_ships, _wave_ships, _dead_ships, _restore_count
		])
		_log_file.flush()
		_log_file.close()
		_log_file = null


func _apply_parallax() -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null or _bg_mat == null:
		return
	_bg_mat.set_shader_parameter("offset", cam.global_position)
	if _bg is SpaceBackground:
		(_bg as SpaceBackground).request_bake()


func _make_roamer_profile() -> NpcProfile:
	var profile := AGGRESSIVE.duplicate() as NpcProfile
	profile.engage_radius = 2400.0
	profile.leash_radius = 5200.0
	profile.attack_style = NpcProfile.AttackStyle.BOLD
	profile.flee_hp_ratio = 0.08
	profile.flee_exit_hp_ratio = 0.35
	profile.low_fuel_ratio = 0.1
	profile.max_speed = 360.0
	return profile


func _make_guard_profile() -> NpcProfile:
	var profile := GUARD.duplicate() as NpcProfile
	profile.engage_radius = 1800.0
	profile.leash_radius = 1100.0
	profile.max_speed = 340.0
	return profile


func _spawn_stations() -> void:
	for team in TEAM_COUNT:
		var home := _team_home(team)
		var side := home.normalized().rotated(PI * 0.5)
		var spots: Array[Vector2] = [home, home + side * 920.0]
		for i in STATIONS_PER_TEAM:
			_spawn_station(team, i, spots[i])


func _spawn_station(team: int, index: int, pos: Vector2) -> SpaceStation:
	var station := STATION_SCENE.instantiate() as SpaceStation
	station.name = "Station-T%d-%d" % [team, index]
	station.team_id = team
	station.position = pos
	station.hp_max = STATION_HP
	station.portal_print = false
	_arena.add_child(station)
	station.destroyed.connect(_on_station_destroyed.bind(station))
	_spawned_stations += 1
	_log("STATION  %s  team=%d hp=%d/%d pos=(%.0f,%.0f) turrets=%d" % [
		station.name, team, station.hp, station.hp_max, pos.x, pos.y, _turret_count(station)
	])
	return station


func _spawn_fleets() -> void:
	for team in TEAM_COUNT:
		var stations := _stations_of(team)
		var home := _team_home(team)
		var inward := -home.normalized()
		var side := inward.rotated(PI * 0.5)
		for i in INITIAL_CRUISERS:
			var pos := home + inward * 280.0 + side * (float(i) - 0.5) * 220.0
			_spawn_ship(
				"T%d-Cruiser-%d" % [team, i], team, _fight_profile, pos, NodePath(), true
			)
		for i in INITIAL_FIGHTERS:
			var station: SpaceStation = stations[i % stations.size()] if not stations.is_empty() else null
			var guard := i < 4 and station != null
			var profile := _guard_profile if guard else _fight_profile
			var pos: Vector2
			var guard_path := NodePath()
			if guard:
				var along := Vector2.UP.rotated(float(i) * 0.7)
				pos = station.position + along * 340.0
				guard_path = station.get_path()
			else:
				var lane := (float(i) - float(INITIAL_FIGHTERS - 1) * 0.5)
				pos = home + inward * 520.0 + side * lane * 70.0
			_spawn_ship("T%d-Fighter-%d" % [team, i], team, profile, pos, guard_path, false)


func _tick_waves(delta: float) -> void:
	for team in TEAM_COUNT:
		_wave_acc[team] += delta
		var due := WAVE_FIRST_DELAY + float(team) * WAVE_TEAM_STAGGER
		if _wave_index[team] > 0:
			due = WAVE_INTERVAL
		if _wave_acc[team] < due:
			continue
		_wave_acc[team] = 0.0
		_wave_index[team] += 1
		_spawn_wave(team)


func _spawn_wave(team: int) -> void:
	var rng := _Rng.stream("wave")
	var count := rng.randi_range(WAVE_MIN, WAVE_MAX)
	var home := _team_home(team)
	var inward := -home.normalized()
	var side := inward.rotated(PI * 0.5)
	var names: PackedStringArray = []
	var cruisers := 1 if count >= 8 and (rng.randi() % 3) == 0 else 0
	for i in count:
		_serial += 1
		var is_cruiser := i < cruisers
		var ring := 640.0 + float(i % 5) * 55.0
		var pos := home + inward.rotated(float(i) * 0.41) * ring + side * float((i % 3) - 1) * 40.0
		var ship_name := "T%d-W%d-%s-%d" % [
			team, _wave_index[team], "Cruiser" if is_cruiser else "Fighter", _serial
		]
		_spawn_ship(ship_name, team, _fight_profile, pos, NodePath(), is_cruiser)
		_wave_ships += 1
		names.append(ship_name)
	_log("WAVE  %s  n=%d  #%d  %s" % [TEAM_NAMES[team], count, _wave_index[team], " ".join(names)])


func _spawn_ship(
	ship_name: String,
	team: int,
	profile: NpcProfile,
	pos: Vector2,
	guard_path: NodePath,
	is_cruiser: bool
) -> Ship:
	var ship := (CRUISER_SCENE if is_cruiser else SHIP_SCENE).instantiate() as Ship
	ship.name = ship_name
	ship.team_id = team
	ship.position = pos
	ship.npc_profile = profile
	ship.guard_target_path = guard_path
	ship.use_player_pilot = false
	ship.hull_tint = TEAM_TINTS[clampi(team, 0, TEAM_TINTS.size() - 1)]
	if not is_cruiser:
		if team == 1:
			ship.player_frames = RED_FRAMES
			ship.npc_frames = RED_FRAMES
		else:
			ship.player_frames = BLUE_FRAMES
			ship.npc_frames = BLUE_FRAMES
	_apply_showcase_hp(ship, is_cruiser)
	_arena.add_child(ship)
	var rot := ship.get_node_or_null("RotationNode") as Node2D
	var home := _team_home(team)
	if rot and home.length_squared() > 0.0001:
		rot.rotation = (-home).angle()
	_wire_ship(ship)
	_spawned_ships += 1
	_log("SPAWN  %s  team=%d hp=%d/%d pos=(%.0f,%.0f)%s" % [
		ship.name, team, ship.hp, ship.hp_max, pos.x, pos.y,
		"  CRUISER" if is_cruiser else ""
	])
	return ship


func _apply_showcase_hp(ship: Ship, is_cruiser: bool) -> void:
	if ship.loadout:
		ship.loadout = ship.loadout.duplicate()
	else:
		ship.loadout = ShipLoadout.make_default()
	ship.loadout.hp_max = CRUISER_HP if is_cruiser else FIGHTER_HP


func _wire_ship(ship: Ship) -> void:
	var id := ship.get_instance_id()
	_last_hp[id] = ship.hp
	_last_band[id] = _hp_band(ship)
	_spawned_at[id] = _elapsed()
	ship.took_hit.connect(_on_ship_hit.bind(ship))
	ship.tree_exiting.connect(_on_ship_exiting.bind(ship))


func _on_ship_hit(ship: Ship) -> void:
	if not is_instance_valid(ship):
		return
	var id := ship.get_instance_id()
	var prev: int = int(_last_hp.get(id, ship.hp_max))
	var dmg := prev - ship.hp
	_last_hp[id] = ship.hp
	var band := _hp_band(ship)
	var prev_band: int = int(_last_band.get(id, 99))
	_last_band[id] = band
	var lethal := ship.hp <= 0
	if not lethal and band == prev_band:
		if dmg < HIT_LOG_DAMAGE:
			return
		var last_at := float(_last_hit_log_at.get(id, -999.0))
		if (_elapsed() - last_at) < HIT_QUIET:
			return
	_last_hit_log_at[id] = _elapsed()
	_log("HIT   %s  %d/%d  (-%d)  %d%%" % [
		ship.name, ship.hp, ship.hp_max, dmg, _hp_pct(ship)
	], false, false)


func _on_ship_exiting(ship: Ship) -> void:
	if ship == null:
		return
	var id := ship.get_instance_id()
	if ship.is_dead or ship.hp <= 0:
		_dead_ships += 1
		var lived := _elapsed() - float(_spawned_at.get(id, 0.0))
		_log("DEAD  %s  team=%d  hp=%d/%d  lived=%.1fs  dead_total=%d" % [
			ship.name, ship.team_id, ship.hp, ship.hp_max, lived, _dead_ships
		], true, true)
	_last_hp.erase(id)
	_last_band.erase(id)
	_last_hit_log_at.erase(id)
	_spawned_at.erase(id)


func _on_station_destroyed(station: SpaceStation) -> void:
	_log("DOWN  %s  team=%d  station wrecked" % [station.name, station.team_id], true, true)


func _restore_all_stations() -> void:
	if not _stations_enabled:
		return
	_restore_count += 1
	for station in _all_stations():
		var before_hp := station.hp
		var was_dead := station.is_destroyed
		var turrets_dead := 0
		for turret in _station_turrets_of(station):
			if turret.is_destroyed:
				turrets_dead += 1
		station.restore()
		_log("RESTORE  %s  team=%d  hp %d->%d/%d  was_dead=%s  turrets_revived=%d/%d" % [
			station.name,
			station.team_id,
			before_hp,
			station.hp,
			station.hp_max,
			str(was_dead),
			turrets_dead,
			_turret_count(station),
		])


func _log_census(tag: String) -> void:
	var alive: Array[int] = [0, 0, 0]
	var hp_sum: Array[int] = [0, 0, 0]
	var hp_max_sum: Array[int] = [0, 0, 0]
	for node in _arena.get_children():
		if not (node is Ship) or (node as Ship).is_dead:
			continue
		var ship := node as Ship
		var team := clampi(ship.team_id, 0, TEAM_COUNT - 1)
		alive[team] += 1
		hp_sum[team] += ship.hp
		hp_max_sum[team] += ship.hp_max
	var parts: PackedStringArray = []
	for team in TEAM_COUNT:
		parts.append("%s ships=%d hp=%d/%d" % [
			TEAM_NAMES[team], alive[team], hp_sum[team], hp_max_sum[team]
		])
	var station_bits: PackedStringArray = []
	for station in _all_stations():
		var live_turrets := 0
		for turret in _station_turrets_of(station):
			if not turret.is_destroyed:
				live_turrets += 1
		station_bits.append("%s hp=%d/%d t=%d/%d%s" % [
			station.name,
			station.hp,
			station.hp_max,
			live_turrets,
			_turret_count(station),
			" DEAD" if station.is_destroyed else "",
		])
	_log("%s  %s  spawned=%d dead=%d waves=%s  |  %s" % [
		tag,
		"  ".join(parts),
		_spawned_ships,
		_dead_ships,
		"%d/%d/%d" % [_wave_index[0], _wave_index[1], _wave_index[2]],
		"  ".join(station_bits),
	])


func _refresh_fps(delta: float) -> void:
	if _fps_label == null:
		return
	_fps_acc += delta
	if _fps_acc < FPS_INTERVAL:
		return
	_fps_acc = 0.0
	var fps := Engine.get_frames_per_second()
	_fps_label.text = "%d FPS" % int(round(fps))
	var band := 0
	if fps >= 50.0:
		band = 2
	elif fps >= 30.0:
		band = 1
	if band == _fps_band:
		return
	_fps_band = band
	if band >= 2:
		_fps_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.42, 1.0))
	elif band == 1:
		_fps_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.28, 1.0))
	else:
		_fps_label.add_theme_color_override("font_color", Color(1.0, 0.28, 0.22, 1.0))


func _refresh_status() -> void:
	if _status_label == null:
		return
	var field := _live_field_counts()
	var team_alive: Array[int] = [0, 0, 0]
	var team_hp: Array[int] = [0, 0, 0]
	var team_hp_max: Array[int] = [0, 0, 0]
	if _arena:
		for node in _arena.get_children():
			if not (node is Ship) or (node as Ship).is_dead:
				continue
			var ship := node as Ship
			var team := clampi(ship.team_id, 0, TEAM_COUNT - 1)
			team_alive[team] += 1
			team_hp[team] += ship.hp
			team_hp_max[team] += ship.hp_max
	var lines: PackedStringArray = [
		"三阵营混战  t=%.1f  观察镜头  滚轮缩放 / 方向键平移" % _elapsed(),
		"单位 %d  小船 %d  大船 %d  炮台 %d  太空站 %d" % [
			int(field["units"]),
			int(field["fighters"]),
			int(field["cruisers"]),
			int(field["turrets"]),
			int(field["stations"]),
		],
		"弹幕 %d  激光 %d  导弹 %d  爆炸 %d" % [
			int(field["kinetics"]),
			int(field["lasers"]),
			int(field["missiles"]),
			int(field["explosions"]),
		],
	]
	for team in TEAM_COUNT:
		lines.append("%s  舰 %d  hp %d/%d  波次 %d" % [
			TEAM_NAMES[team], team_alive[team], team_hp[team], team_hp_max[team], _wave_index[team]
		])
	lines.append("累计生成 %d  阵亡 %d  站恢复 %d  日志 user://space_showcase.log" % [
		_spawned_ships, _dead_ships, _restore_count
	])
	var text := "\n".join(lines)
	if text != _last_status:
		_status_label.text = text
		_last_status = text


func _live_field_counts() -> Dictionary:
	var fighters := 0
	var cruisers := 0
	var stations := 0
	if _arena:
		for child in _arena.get_children():
			if child is BattlecruiserShip:
				if not (child as Ship).is_dead:
					cruisers += 1
			elif child is Ship:
				if not (child as Ship).is_dead:
					fighters += 1
			elif child is SpaceStation:
				if not (child as SpaceStation).is_destroyed:
					stations += 1
	var turrets := 0
	for turret in _station_turrets():
		if not turret.is_destroyed:
			turrets += 1
	var kinetics := 0
	if projectile_pool != null and projectile_pool.has_method("kinetic_count"):
		kinetics = int(projectile_pool.call("kinetic_count"))
	var lasers := 0
	if laser_vfx_batch != null and laser_vfx_batch.has_method("beam_count"):
		lasers = int(laser_vfx_batch.call("beam_count"))
	var missiles := 0
	var explosions := 0
	if is_inside_tree():
		missiles = get_tree().get_nodes_in_group(&"homing_missile").size()
		explosions = get_tree().get_nodes_in_group(_Fx.FX_GROUP).size()
	return {
		"fighters": fighters,
		"cruisers": cruisers,
		"stations": stations,
		"turrets": turrets,
		"units": fighters + cruisers + stations + turrets,
		"kinetics": kinetics,
		"lasers": lasers,
		"missiles": missiles,
		"explosions": explosions,
	}


func _team_home(team: int) -> Vector2:
	return Vector2.from_angle(-PI * 0.5 + TAU * float(team) / float(TEAM_COUNT)) * HOME_RADIUS


func _all_stations() -> Array[SpaceStation]:
	var list: Array[SpaceStation] = []
	for child in _arena.get_children():
		if child is SpaceStation:
			list.append(child as SpaceStation)
	return list


func _stations_of(team: int) -> Array[SpaceStation]:
	var list: Array[SpaceStation] = []
	for station in _all_stations():
		if station.team_id == team:
			list.append(station)
	return list


func _station_turrets_of(station: Node) -> Array[StationTurret]:
	var list: Array[StationTurret] = []
	if station == null:
		return list
	for child in station.get_children():
		if child is StationTurret:
			list.append(child as StationTurret)
	return list


func _turret_count(station: Node) -> int:
	return _station_turrets_of(station).size()


func _hp_band(ship: Ship) -> int:
	if ship.hp_max <= 0:
		return 0
	return int(ceil(100.0 * float(maxi(ship.hp, 0)) / float(ship.hp_max) / float(HP_BAND)))


func _hp_pct(ship: Ship) -> int:
	if ship.hp_max <= 0:
		return 0
	return int(100.0 * float(ship.hp) / float(ship.hp_max))


func _elapsed() -> float:
	return float(Time.get_ticks_usec() - _started_usec) / 1_000_000.0


func _open_log() -> void:
	var abs_path := _log_path
	if _log_path.begins_with("user://") or _log_path.begins_with("res://"):
		abs_path = ProjectSettings.globalize_path(_log_path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	_log_file = FileAccess.open(abs_path, FileAccess.WRITE)
	if _log_file == null:
		var fallback := "res://.godot/space_showcase.log"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.godot"))
		_log_file = FileAccess.open(fallback, FileAccess.WRITE)
		abs_path = ProjectSettings.globalize_path(fallback)
	if _log_file == null:
		push_error("space_showcase: cannot write log (%s)" % FileAccess.get_open_error())
		print("[showcase] log file unavailable")
		return
	print("[showcase] log file: %s" % abs_path)


func _log(msg: String, to_console: bool = true, flush_now: bool = true) -> void:
	var line := "[showcase t=%.1f] %s" % [_elapsed(), msg]
	if to_console:
		print(line)
	if _log_file:
		_log_file.store_line(line)
		if flush_now:
			_log_file.flush()


func configure_benchmark(opts: Dictionary) -> void:
	var roster_opts: Dictionary = opts.get("combat_roster", {})
	if not roster_opts.is_empty() and combat_roster != null:
		if roster_opts.has("force_linear_queries"):
			combat_roster.force_linear_queries = bool(roster_opts["force_linear_queries"])
		if roster_opts.has("force_spatial_queries"):
			combat_roster.force_spatial_queries = bool(roster_opts["force_spatial_queries"])
		if roster_opts.has("enable_bucket_cache"):
			combat_roster.enable_bucket_cache = bool(roster_opts["enable_bucket_cache"])
		if roster_opts.has("spatial_min_count"):
			combat_roster.spatial_min_count = int(roster_opts["spatial_min_count"])
	if opts.has("log_path"):
		_reopen_log(String(opts["log_path"]))
	var isolate: Dictionary = opts.get("isolate", {})
	_isolate_applied = isolate.duplicate(true)
	if isolate.has("background"):
		_apply_isolate(_bg, String(isolate["background"]))
	if isolate.has("celestial"):
		_apply_isolate(get_node_or_null("CelestialLayer"), String(isolate["celestial"]))
	if isolate.has("portal"):
		for station in _all_stations():
			_apply_isolate(station.get_node_or_null("Portal"), String(isolate["portal"]))
	if isolate.has("hud"):
		_apply_isolate(get_node_or_null("PlayerHud"), String(isolate["hud"]))
		_apply_isolate(get_node_or_null("StatusLayer"), String(isolate["hud"]))
	if isolate.has("stations"):
		_stations_enabled = String(isolate["stations"]) != "stop_script"
		for station in _all_stations():
			_apply_isolate(station, String(isolate["stations"]))
	if isolate.has("npcs"):
		var npc_mode := String(isolate["npcs"])
		if npc_mode == "stop_script":
			_reinforcing = false
		for child in _arena.get_children():
			if child is Ship:
				_apply_isolate(child, npc_mode)
	if isolate.has("turrets"):
		for turret in _station_turrets():
			_apply_isolate(turret, String(isolate["turrets"]))
	if isolate.has("weapons"):
		_apply_weapon_isolate(String(isolate["weapons"]))
	if opts.has("turret_count"):
		_scale_turrets(int(opts["turret_count"]))
	if opts.has("npc_count"):
		_scale_npcs(int(opts["npc_count"]))


func benchmark_snapshot() -> Dictionary:
	var ships_visible := 0
	var ships_processing := 0
	var ships_colliding := 0
	var ships_can_fire := 0
	for child in _arena.get_children():
		if not (child is Ship) or (child as Ship).is_dead:
			continue
		var ship := child as Ship
		if ship.visible:
			ships_visible += 1
		if ship.process_mode != Node.PROCESS_MODE_DISABLED:
			ships_processing += 1
		if ship.collision_layer != 0 or ship.collision_mask != 0:
			ships_colliding += 1
		if not bool(ship.get_meta(&"showcase_block_fire", false)):
			ships_can_fire += 1
	var active_turrets := 0
	var turrets_physics := 0
	var turrets_can_fire := 0
	for turret in _station_turrets():
		if turret.is_destroyed:
			continue
		if turret.process_mode != Node.PROCESS_MODE_DISABLED:
			active_turrets += 1
		if turret.is_physics_processing():
			turrets_physics += 1
		if not bool(turret.get_meta(&"showcase_block_fire", false)):
			turrets_can_fire += 1
	var projectiles := 0
	var missiles := 0
	var explosions := 0
	var pool_idle := 0
	var pool_live := 0
	var kinetics := 0
	if projectile_pool != null:
		if projectile_pool.has_method("idle_count"):
			pool_idle = int(projectile_pool.call("idle_count"))
		if projectile_pool.has_method("live_count"):
			pool_live = int(projectile_pool.call("live_count"))
		if projectile_pool.has_method("kinetic_count"):
			kinetics = int(projectile_pool.call("kinetic_count"))
	if is_inside_tree():
		# 动能弹在池数组里，不再进 "projectile" 组；节点弹仍计入 live_count。
		projectiles = pool_live
		if projectiles <= 0:
			projectiles = get_tree().get_nodes_in_group(&"projectile").size()
		if kinetics <= 0:
			kinetics = maxi(0, projectiles - get_tree().get_nodes_in_group(&"homing_missile").size())
		missiles = get_tree().get_nodes_in_group(&"homing_missile").size()
		explosions = get_tree().get_nodes_in_group(_Fx.FX_GROUP).size()
	var roster_snapshot: Dictionary = {}
	if combat_roster != null and combat_roster.has_method("get_query_stats"):
		roster_snapshot = combat_roster.get_query_stats()
	return {
		"elapsed_s": _elapsed(),
		"ships": ships_processing,
		"ships_visible": ships_visible,
		"ships_processing": ships_processing,
		"ships_colliding": ships_colliding,
		"ships_can_fire": ships_can_fire,
		"turrets": active_turrets,
		"turrets_physics": turrets_physics,
		"turrets_can_fire": turrets_can_fire,
		"stations": _all_stations().size(),
		"spawned_ships": _spawned_ships,
		"dead_ships": _dead_ships,
		"wave_ships": _wave_ships,
		"restores": _restore_count,
		"projectiles": projectiles,
		"kinetics": kinetics,
		"missiles": missiles,
		"explosions": explosions,
		"pool_idle": pool_idle,
		"pool_live": pool_live,
		"roster": roster_snapshot,
		"isolate": _isolate_applied,
		"reinforcing": _reinforcing,
	}


func _apply_isolate(node: Node, mode: String) -> void:
	if node == null:
		return
	match mode:
		"hide":
			_set_node_visible(node, false)
		"stop_script":
			node.process_mode = Node.PROCESS_MODE_DISABLED
			_set_node_visible(node, false)
		"stop_physics":
			node.set_physics_process(false)
			for child in node.get_children():
				child.set_physics_process(false)
		"stop_collision":
			_set_collision_enabled(node, false)
		"stop_fire":
			node.set_meta(&"showcase_block_fire", true)
		_:
			push_warning("space_showcase: unknown isolate mode %s" % mode)


func _apply_weapon_isolate(mode: String) -> void:
	match mode:
		"projectiles_only":
			Weapon.block_laser_and_melee = true
			_stop_active_beams()
		_:
			push_warning("space_showcase: unknown weapon isolate %s" % mode)


func _stop_active_beams() -> void:
	if _arena:
		for child in _arena.get_children():
			if child is Ship:
				_stop_ship_beams(child as Ship)
	for turret in _station_turrets():
		if turret.has_method("_stop_laser_weapons"):
			turret.call("_stop_laser_weapons")


func _stop_ship_beams(ship: Ship) -> void:
	for slot in ship.weapon_slots:
		if slot == null or not is_instance_valid(slot.weapon):
			continue
		if slot.weapon is LaserWeapon:
			(slot.weapon as LaserWeapon).stop_casting()


func _set_node_visible(node: Node, on: bool) -> void:
	if node is CanvasItem:
		(node as CanvasItem).visible = on
	elif node is CanvasLayer:
		(node as CanvasLayer).visible = on


func _set_collision_enabled(node: Node, on: bool) -> void:
	if node is CollisionObject2D:
		var body := node as CollisionObject2D
		if on:
			return
		body.collision_layer = 0
		body.collision_mask = 0
		if body is Area2D:
			(body as Area2D).monitoring = false
			(body as Area2D).monitorable = false
	for child in node.get_children():
		_set_collision_enabled(child, on)


func _reopen_log(path: String) -> void:
	if _log_file:
		_log_file.flush()
		_log_file.close()
		_log_file = null
	_log_path = path
	_open_log()


func _station_turrets() -> Array[StationTurret]:
	var list: Array[StationTurret] = []
	for station in _all_stations():
		list.append_array(_station_turrets_of(station))
	return list


func _scale_turrets(count: int) -> void:
	var turrets := _station_turrets()
	if count <= 0:
		for turret in turrets:
			turret.process_mode = Node.PROCESS_MODE_DISABLED
			turret.visible = false
			turret.set_physics_process(false)
		return
	for i in turrets.size():
		var on := i < count
		turrets[i].visible = on
		turrets[i].process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		turrets[i].set_physics_process(on)
	var station := _all_stations()[0] if not _all_stations().is_empty() else null
	if station == null or TURRET_SCENE == null:
		return
	var extra := count - turrets.size()
	for i in extra:
		var clone := TURRET_SCENE.instantiate() as StationTurret
		if clone == null:
			continue
		var angle := TAU * float(i) / float(maxi(extra, 1))
		clone.position = Vector2.from_angle(angle) * (280.0 + float(i % 6) * 18.0)
		clone.scale = Vector2(0.56, 0.56)
		clone.name = "BenchTurret%d" % i
		station.add_child(clone)


func _scale_npcs(count: int) -> void:
	var npcs: Array[Ship] = []
	for child in _arena.get_children():
		if child is Ship:
			npcs.append(child as Ship)
	if count <= 0:
		_reinforcing = false
		_set_npc_process(false)
		return
	for i in npcs.size():
		var on := i < count
		npcs[i].visible = on
		npcs[i].process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	var extra := count - npcs.size()
	for i in extra:
		var team := i % TEAM_COUNT
		var pos := Vector2(420 + (i % 8) * 70, -200 + (i / 8) * 80)
		_spawn_ship("BenchNpc%d" % i, team, AGGRESSIVE, pos, NodePath(), false)
		_extra_npcs += 1


func _set_npc_process(on: bool) -> void:
	for child in _arena.get_children():
		if child is Ship:
			child.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
			(child as CanvasItem).visible = on


func _set_turret_physics(on: bool) -> void:
	for turret in _station_turrets():
		turret.set_physics_process(on)
