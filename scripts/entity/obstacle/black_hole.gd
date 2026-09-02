extends Node2D

var mass:float # 质量
var gravitational_coefficient : float 

@export var sprite:Sprite2D
@export var collisionshape:CollisionShape2D

@export var black_hole_mass:float=1
@onready var init_radius:float=collisionshape.shape.radius

func change_size(new_size):
	sprite.texture.width=new_size
	sprite.texture.height=new_size
	collisionshape.shape.radius=new_size/2

func increase_size(delta_size):
	sprite.texture.width+=delta_size
	sprite.texture.height+=delta_size
	collisionshape.shape.radius+=delta_size/2

func add_mass(delta_mass:float):
	black_hole_mass+=delta_mass
	increase_size(delta_mass*100)

func _on_body_entered(body:Node2D) -> void:
	if !is_multiplayer_authority():return
	if body.is_in_group("balls"):
		add_mass(body.ball_mass)
		body.queue_free()
	if body.has_method("enter_black_hole"):
		body.set("is_in_black_hole", true)
		body.enter_black_hole()



func _on_body_exited(body: Node2D) -> void:
	if !is_multiplayer_authority():return
	if body.has_method("enter_black_hole"):
		body.set("is_in_black_hole", false)
