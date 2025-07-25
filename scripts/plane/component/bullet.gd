extends Area2D

var speed:int=600

var direction:Vector2

func start(new_direction:Vector2):
	direction=new_direction
	rotation=new_direction.angle()

func _process(delta):
	global_position+=direction*speed*delta
	