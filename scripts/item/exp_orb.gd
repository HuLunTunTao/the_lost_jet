class_name exp_orb extends "res://scripts/item/base_item.gd"

@onready var mat := $TextureRect.material as ShaderMaterial

var add_exp_value:int=10 # 增加的经验值

func local_process(delta:float):
	color_change(delta)


var t :float

func _ready():
	randomize()
	t=randf()

func color_change(delta:float):
	t += delta * 0.1
	mat.set_shader_parameter("time", t)
	
func server_process(delta:float):
	pass
	# var collision=move_and_collide(velocity*delta)
	# if collision:
	# 	var collider=collision.get_collider()
	# 	print("collision %s"%collider.name)
	# 	if collider is Plane:
	# 		collider.add_exp_value(add_exp_value)
	# 		queue_free()
	
func player_touch(player:CharacterBody2D):
	player.add_exp_value(add_exp_value)
	queue_free()
