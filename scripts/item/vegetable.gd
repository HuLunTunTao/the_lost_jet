extends "res://scripts/item/base_item.gd"

@export var team_id:=0
@onready var animated_sprite_2d: AnimatedSprite2D = $AnimatedSprite2D

var direction:Vector2
var is_ok_to_touch_player:bool=false

@onready var multiplayer_synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer

func _ready():
	super._ready()
	set_sprite_by_id(team_id)
	await get_tree().create_timer(0.5).timeout
	is_ok_to_touch_player=true
	multiplayer_synchronizer.synchronized.connect(_on_multiplayer_synchronizer_synchronized)


func _on_multiplayer_synchronizer_synchronized():
	set_sprite_by_id(team_id)

func start(new_direction:Vector2,speed:float=650):
	direction=new_direction
	rotation=new_direction.angle()
	velocity+=new_direction*speed

func server_process(delta):
	var collision=move_and_collide(velocity * delta)
	# if collision:
	# 	var collider=collision.get_collider()
	# 	if collider != owner and collider is CharacterBody2D:
	# 		if collider.has_method("hit"): # 命中目标，调用目标函数
	# 			collider.hit(30) #  
	# 		queue_free()

func player_touch(player:CharacterBody2D):
	if is_ok_to_touch_player:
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
