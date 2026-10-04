extends CharacterBody2D

var max_life_value:int=100
var life_value:int=100

@onready var life_progress_bar:TextureProgressBar=$LifeProgressBarParent/LifeProgressBar


@onready var exp_orb_scene:PackedScene=preload("res://scene/entity/item/exp_orb.tscn")



func _ready():
	life_progress_bar.visible=false
	life_progress_bar.max_value=max_life_value
	life_progress_bar.value=life_value

func _process(_delta):


	if multiplayer.get_unique_id()!=1: # 非主机时 不处理物理
			process_mode=PROCESS_MODE_DISABLED
	else:
		move_and_slide()


func hit(damage:int):
	if multiplayer.get_unique_id()==1:
		life_progress_bar.visible=true
		life_value-=damage
		life_progress_bar.value=life_value
		if life_value<=0:
			var num:int = randi_range(1, 2)
			for i in range(num):
				var exp_orb_node=exp_orb_scene.instantiate()
				exp_orb_node.global_position=global_position
				get_tree().current_scene.add_child(exp_orb_node,true)

			queue_free()
