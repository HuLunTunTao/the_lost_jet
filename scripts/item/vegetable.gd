extends "res://scripts/item/base_item.gd"

@export var team_id:=0
@onready var animated_sprite_2d: AnimatedSprite2D = $AnimatedSprite2D

func _ready():
	super._ready()
	set_sprite_by_id(team_id)


func player_touch(player:CharacterBody2D):
	player.veg_touch(team_id)
	queue_free()

func set_sprite_by_name(sprite_name:String):
	if sprite_name in ["potato","tomato"]:
		animated_sprite_2d.play(sprite_name)

func set_sprite_by_id(id:int):
	if id==0:
		set_sprite_by_name("potato")
	elif id==1:
		set_sprite_by_name("tomato")
	else:
		set_sprite_by_name("potato")
