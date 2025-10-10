class_name exp_orb extends "res://scripts/item/base_item.gd"

@onready var mat := $TextureRect.material as ShaderMaterial

var add_exp_value:int=10 # 增加的经验值

func local_process(delta:float):
	color_change(delta)


var t :float

func _ready():
	randomize()
	t=randf()

	mat = mat.duplicate() as ShaderMaterial #确保不同经验球不共享同一材质 以避免所有经验球颜色一样
	$TextureRect.material = mat

func color_change(delta:float):
	t += delta * 0.1
	mat.set_shader_parameter("time", t)
	
func server_process(delta:float):
	pass
	
	
func player_touch(player:CharacterBody2D):
	# player.add_exp_value(add_exp_value)
	player.add_hp(20)
	queue_free()
