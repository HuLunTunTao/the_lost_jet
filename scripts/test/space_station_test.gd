extends Ground

## 验收：飞进中枢闸门看 [station] enter / exit；右侧敌舰应被炮台自动点名。

const SHIP_SCENE: PackedScene = preload("res://scene/entity/ship/ship.tscn")
const AGGRESSIVE: NpcProfile = preload("res://resource/ship/npc/aggressive.tres")

## 只改这艘靶舰。12 座炮台都能 360° 打到它（激光还穿站体），默认 500 血约 0.2s 就没。
@export var dummy_hp: int = 20000


func _ready() -> void:
	super._ready()
	var player := get_player_ship()
	var observer := get_node_or_null("ObserverCamera") as Camera2D
	if observer:
		observer.make_current()
	elif player:
		var cam := player.get_node_or_null("Camera2D") as Camera2D
		if cam:
			cam.make_current()
	if player:
		if player is Ship:
			var rot := (player as Ship).get_node_or_null("RotationNode") as Node2D
			if rot:
				rot.rotation = Vector2.UP.angle()
	_spawn_hostile_dummy()


func _spawn_hostile_dummy() -> void:
	var dummy := SHIP_SCENE.instantiate() as Ship
	dummy.name = "HostileDummy"
	dummy.team_id = 1
	dummy.position = Vector2(520, 0)
	dummy.npc_profile = AGGRESSIVE
	if dummy.loadout:
		dummy.loadout = dummy.loadout.duplicate()
	else:
		dummy.loadout = ShipLoadout.make_default()
	dummy.loadout.hp_max = dummy_hp
	add_child(dummy)
