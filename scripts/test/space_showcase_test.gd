extends Ground

## 综合验收：太空站、多队飞船、远景行星/恒星（Parallax2D）与视差星空。

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const CRUISER_SCENE: PackedScene = preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const GUARD: NpcProfile = preload("res://resource/ship/npc/guard.tres")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")
const NORMAL: NpcProfile = preload("res://resource/ship/npc/normal.tres")
const SHOWCASE_HP := 12000

@onready var _bg: ColorRect = $BackgroundLayer/SpaceBackground
@onready var _observer: Camera2D = $ObserverCamera
@onready var _arena: Node2D = $Arena

var _bg_mat: ShaderMaterial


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
