extends Node2D

@onready var _hud: ShipAmmoHud = $ShipAmmoHud
@onready var _player: Ship = $PlayerShip


func _ready() -> void:
	_hud.ship = _player
	var cam := _player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.make_current()
