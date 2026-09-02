extends Ground

var ground_property

func _init() -> void:
	player_hud_scene = PLANE_HUD_SCENE


func _ready() -> void:
	super._ready()
	$Plane.is_game_started=true


func get_black_holes():
	return $BlackHoles.get_children()