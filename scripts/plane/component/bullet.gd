extends CharacterBody2D

var speed:int=600

var direction:Vector2

var bullet_owner:Node2D = null

var team_id:int

func _ready():
	if multiplayer.get_unique_id()!=1:
		set_process(false)
	await get_tree().create_timer(5).timeout
	queue_free()

# func start(new_direction:Vector2):
# 	direction=new_direction
# 	rotation=new_direction.angle()
# 	velocity+=new_direction*speed
func setup(new_global_position:Vector2,new_direction:Vector2,new_team_id:int):
	global_position=new_global_position
	team_id=new_team_id
	direction=new_direction
	rotation=new_direction.angle()
	velocity+=new_direction*speed

func _process(delta):
	# move_and_slide()
	# global_position+=direction*speed*delta
	var collision=move_and_collide(velocity * delta)
	if collision:
		var collider=collision.get_collider()
		if collider is CharacterBody2D:
			if collider is plane and collider.team_id==team_id: return
			if collider.has_method("hit"): # 命中目标，调用目标函数
				collider.hit(30) #  
			queue_free()
		if collider is StaticBody2D:
			queue_free()
	
