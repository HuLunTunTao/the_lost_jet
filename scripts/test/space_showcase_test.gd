extends Ground

## 综合验收：太空站、多队飞船、远景行星/恒星（Parallax2D）与视差星空。

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const CRUISER_SCENE: PackedScene = preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const GUARD: NpcProfile = preload("res://resource/ship/npc/guard.tres")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const NORMAL: NpcProfile = preload("res://resource/ship/npc/normal.tres")
const SHOWCASE_HP := 12000
const TURRET_SCENE: PackedScene = preload("res://scene/entity/building/station_turret.tscn")

@onready var _bg: ColorRect = $BackgroundLayer/SpaceBackground
@onready var _observer: Camera2D = $ObserverCamera
@onready var _arena: Node2D = $Arena

var _bg_mat: ShaderMaterial
var _extra_npcs: int = 0


func _ready() -> void:
	super._ready()
	if _bg and _bg.material is ShaderMaterial:
		_bg_mat = _bg.material as ShaderMaterial
	if _observer:
		_observer.make_current()
	var player := get_player_ship()
	if player is Ship:
		var rot := (player as Ship).get_node_or_null("RotationNode") as Node2D
		if rot:
			rot.rotation = Vector2.UP.angle()
	_spawn_squads()
	_apply_parallax()


func _process(_delta: float) -> void:
	_apply_parallax()


func _apply_parallax() -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null or _bg_mat == null:
		return
	_bg_mat.set_shader_parameter("offset", cam.global_position)


func _spawn_squads() -> void:
	_spawn_ship("BlueGuardL", 0, GUARD, Vector2(-220, -140), NodePath("SpaceStation"))
	_spawn_ship("BlueGuardR", 0, GUARD, Vector2(220, -140), NodePath("SpaceStation"))
	_spawn_ship("BluePatrol", 0, NORMAL, Vector2(0, -420), NodePath())
	_spawn_ship("RedRaiderA", 1, AGGRESSIVE, Vector2(720, 60), NodePath())
	_spawn_ship("RedRaiderB", 1, AGGRESSIVE, Vector2(-680, 220), NodePath())
	_spawn_ship("RedRaiderC", 1, AGGRESSIVE, Vector2(560, -360), NodePath())
	_spawn_cruiser("RedCruiser", 1, Vector2(980, -180))


func _spawn_ship(
	ship_name: String,
	team: int,
	profile: NpcProfile,
	pos: Vector2,
	guard_path: NodePath
) -> Ship:
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = ship_name
	ship.team_id = team
	ship.position = pos
	ship.npc_profile = profile
	ship.guard_target_path = guard_path
	_apply_showcase_hp(ship)
	_arena.add_child(ship)
	return ship


func _spawn_cruiser(ship_name: String, team: int, pos: Vector2) -> Ship:
	var ship := CRUISER_SCENE.instantiate() as Ship
	ship.name = ship_name
	ship.team_id = team
	ship.position = pos
	ship.npc_profile = AGGRESSIVE
	_apply_showcase_hp(ship)
	_arena.add_child(ship)
	return ship


func _apply_showcase_hp(ship: Ship) -> void:
	if ship.loadout:
		ship.loadout = ship.loadout.duplicate()
	else:
		ship.loadout = ShipLoadout.make_default()
	ship.loadout.hp_max = SHOWCASE_HP


func configure_benchmark(opts: Dictionary) -> void:
	if bool(opts.get("no_background", false)):
		if _bg:
			_bg.visible = false
	if bool(opts.get("no_celestial", false)):
		var celestial := get_node_or_null("CelestialLayer") as Node
		if celestial:
			celestial.process_mode = Node.PROCESS_MODE_DISABLED
			celestial.visible = false
	if bool(opts.get("no_portal", false)):
		var portal := _arena.get_node_or_null("SpaceStation/Portal") as CanvasItem
		if portal:
			portal.visible = false
			if portal is Area2D:
				(portal as Area2D).monitoring = false
	if bool(opts.get("no_hud", false)):
		var hud := get_node_or_null("PlayerHud") as CanvasItem
		if hud:
			hud.visible = false
	if bool(opts.get("no_station", false)):
		var station := _arena.get_node_or_null("SpaceStation") as Node
		if station:
			station.process_mode = Node.PROCESS_MODE_DISABLED
			station.visible = false
	if bool(opts.get("no_npcs", false)):
		_set_npc_process(false)
	if opts.has("turret_count"):
		_scale_turrets(int(opts["turret_count"]))
	if opts.has("npc_count"):
		_scale_npcs(int(opts["npc_count"]))
	if bool(opts.get("combat_idle", false)):
		_set_turret_physics(false)


func _station_turrets() -> Array[StationTurret]:
	var list: Array[StationTurret] = []
	var station := _arena.get_node_or_null("SpaceStation") as Node
	if station == null:
		return list
	for child in station.get_children():
		if child is StationTurret:
			list.append(child as StationTurret)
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
	var station := _arena.get_node_or_null("SpaceStation") as Node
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
		if child is Ship and child.name != "PlayerShip":
			npcs.append(child as Ship)
	if count <= 0:
		_set_npc_process(false)
		return
	for i in npcs.size():
		var on := i < count
		npcs[i].visible = on
		npcs[i].process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	var extra := count - npcs.size()
	for i in extra:
		var team := 1 if (i % 2) == 0 else 0
		var pos := Vector2(420 + (i % 8) * 70, -200 + (i / 8) * 80)
		_spawn_ship("BenchNpc%d" % i, team, AGGRESSIVE, pos, NodePath())
		_extra_npcs += 1


func _set_npc_process(on: bool) -> void:
	for child in _arena.get_children():
		if child is Ship and child.name != "PlayerShip":
			child.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
			(child as CanvasItem).visible = on


func _set_turret_physics(on: bool) -> void:
	for turret in _station_turrets():
		turret.set_physics_process(on)
