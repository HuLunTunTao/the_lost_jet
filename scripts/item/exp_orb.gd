extends "res://scripts/item/base_item.gd"

@onready var mat := $TextureRect.material as ShaderMaterial

func local_process(delta:float):
	color_change(delta)


var hue: float = 0.0
var speed: float = 0.1  # 控制彩虹循环的速度

var t := randf()

func color_change(delta:float):
	t += delta * 0.1
	mat.set_shader_parameter("time", t)
	
