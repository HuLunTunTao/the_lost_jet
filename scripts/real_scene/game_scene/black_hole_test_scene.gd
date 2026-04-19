extends Node2D

var ground_property

func _ready() -> void:

	# 初始化uid
	var plane_hud_scene=preload("res://scene/ui_component/plane_hud.tscn")
	Session.hud=plane_hud_scene.instantiate()
	get_tree().current_scene.add_child(Session.hud)

	# 初始化飞机
	$Plane.is_game_started=true


func get_black_holes():
	return $BlackHoles.get_children()