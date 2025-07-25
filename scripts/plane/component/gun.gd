extends Node2D

@export var bullet_scene:PackedScene

var can_fire:bool=true
var weapon_cd:float=0.5 #冷却时间

func weapon_fire(direction:Vector2):
	if bullet_scene and can_fire:
		var bullet=bullet_scene.instantiate() as Node2D
		bullet.start(direction)
		bullet.global_position=global_position
		get_tree().current_scene.add_child(bullet,true)

		can_fire=false
		await get_tree().create_timer(weapon_cd).timeout
		can_fire=true