extends CharacterBody2D

const _Probe := preload("res://scripts/debug/perf_probe.gd")

var speed:int=600

var direction:Vector2

var bullet_owner:Node2D = null

var team_id:int

var damage:int=30

var damage_type: CombatDamage.Type = CombatDamage.Type.KINETIC

func _ready():
	if multiplayer.get_unique_id()!=1:
		set_process(false)
	await get_tree().create_timer(5).timeout
	queue_free()

func setup(new_global_position:Vector2,new_direction:Vector2,new_team_id:int,new_damage:int=30,new_color:Color=Color.WHITE,new_speed:int=-1,new_damage_type:CombatDamage.Type=CombatDamage.Type.KINETIC):
	global_position=new_global_position
	team_id=new_team_id
	direction=new_direction
	damage=new_damage
	damage_type=new_damage_type
	rotation=new_direction.angle()
	var use_speed:int=speed if new_speed<0 else new_speed
	velocity+=new_direction*use_speed
	modulate=new_color

func _process(delta):
	var started := _Probe.begin()
	var collision=move_and_collide(velocity * delta)
	if collision:
		var collider=collision.get_collider()
		if collider is CharacterBody2D:
			if collider.get("team_id")==team_id:
				_Probe.end(&"Bullet.process", started)
				return
			if collider.has_method("hit"): # 命中目标，调用目标函数
				CombatDamage.apply_to(collider, float(damage), damage_type)
			queue_free()
		if collider is StaticBody2D:
			if collider.has_method("hit"):
				CombatDamage.apply_to(collider, float(damage), damage_type)
			queue_free()
	_Probe.end(&"Bullet.process", started)
