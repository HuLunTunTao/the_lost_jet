extends CharacterBody2D

var speed:int=600

var direction:Vector2

var bullet_owner:Node2D = null

var team_id:int

var damage:int=30

func _ready():
	if multiplayer.get_unique_id()!=1:
		set_process(false)
	await get_tree().create_timer(5).timeout
	queue_free()

func setup(new_global_position:Vector2,new_direction:Vector2,new_team_id:int,new_damage:int=30,new_color:Color=Color.WHITE,new_speed:int=-1):
	global_position=new_global_position
	team_id=new_team_id
	direction=new_direction
	damage=new_damage
	rotation=new_direction.angle()
	var use_speed:int=speed if new_speed<0 else new_speed
	velocity+=new_direction*use_speed
	modulate=new_color

func _process(delta):
	var collision=move_and_collide(velocity * delta)
	if collision:
		var collider=collision.get_collider()
		if collider is CharacterBody2D:
			if collider.get("team_id")==team_id: return
			if collider.has_method("hit"): # 命中目标，调用目标函数
				collider.hit(damage)
			queue_free()
		if collider is StaticBody2D:
			if collider.has_method("hit"):
				collider.hit(damage)
			queue_free()
