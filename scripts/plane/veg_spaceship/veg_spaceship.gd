extends Node2D

var input_multiplayer_authority:int

@export var team_id:int=0

# 运动控制变量，同步自多人同步器
var roat:int=0
var orbit_trans:int=0


# 开火控制
var toward_direction:Vector2=Vector2.ZERO # 鼠标相对于自己的朝向
var is_firing:bool=false

@onready var veg_spaceship_input_multiplayer_synchronizer:MultiplayerSynchronizer=$VegSpaceshipInputMultiplayerSynchronizer
@onready var spaceship:Node2D=$Spaceship

var orbital_radius:Array[float]=[120,160,200,240,280,320]
var now_orbit_index:int=0

# 变长和变短
var sizes=[30,40,60,80,100,120,140,160,200]
var now_size_index:int=1
@onready var color_rect: ColorRect = $Spaceship/ColorRect
@onready var collision_shape_2d: CollisionShape2D = $Spaceship/CollisionShape2D

func _ready():
	veg_spaceship_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)
	spaceship.position.x=orbital_radius[now_orbit_index]
	# print("%s input_multiplayer_authority=%s"%[name , input_multiplayer_authority])

	if team_id==0:
		color_rect.color=Color(1,1,0.1,1) #yellow
	elif team_id==1:
		color_rect.color=Color(0.78,0.06,0,1) #red


func server_process(delta:float):
	synchronize_input()
	move(delta)
	damp(delta)
	fire()
	

func local_process(delta:float):
	pass

func _process(delta:float):

	# if is_multiplayer_authority():
	if multiplayer.is_server():
		server_process(delta)
	local_process(delta)
	

func synchronize_input():
	
	roat=veg_spaceship_input_multiplayer_synchronizer.roat
	orbit_trans=veg_spaceship_input_multiplayer_synchronizer.orbit_trans
	toward_direction=veg_spaceship_input_multiplayer_synchronizer.toward_direction
	is_firing=veg_spaceship_input_multiplayer_synchronizer.is_firing
	# print("%s %s %d %d"%[multiplayer.get_unique_id(),name,veg_spaceship_input_multiplayer_synchronizer.roat,veg_spaceship_input_multiplayer_synchronizer.orbit_trans])


@export var acceleration:float=1.0
var angular_velocity:float=0.0
var zeta:float=0.5 # 阻尼加速度
var max_speed:float=10

func move(delta:float):
	if roat>0:
		angular_velocity+=acceleration*delta
	elif roat<0:
		angular_velocity-=acceleration*delta
	rotation+=angular_velocity*delta
	
	
	if orbit_trans==1:
		now_orbit_index=min(now_orbit_index+1,orbital_radius.size()-1)
		spaceship.position.x=orbital_radius[now_orbit_index]
	elif orbit_trans==-1:
		now_orbit_index=max(now_orbit_index-1,0)
		spaceship.position.x=orbital_radius[now_orbit_index]

func damp(delta: float) -> void:
	if angular_velocity > 0:
		angular_velocity -=  zeta * delta
	elif angular_velocity < 0:
		angular_velocity +=  zeta * delta
	
	if angular_velocity>=max_speed:angular_velocity=max_speed
	elif angular_velocity<=-max_speed:angular_velocity=-max_speed

func _on_area_2d_body_entered(body: Node2D) -> void:

	if body is item:
		body.player_touch(self)

func stretch_collision_shape(target_length: float, duration: float = 0.5):
	var shape:=collision_shape_2d.shape
	var new_size = Vector2(shape.size.x, target_length)
	var tween = get_tree().create_tween()
	tween.tween_property(shape, "size", new_size, duration)

func stretch_visual(target_length: float, duration: float = 0.5):
	var tween = get_tree().create_tween()
	tween.tween_property(color_rect, "size:y", target_length, duration)
	tween.tween_property(color_rect, "position:y", -(target_length/2), duration)

func veg_touch(veg_team_id:int): #与蔬菜接触
	if veg_team_id==team_id: 
		# 变短
		now_size_index=max(now_size_index-1,0)
		stretch_collision_shape(sizes[now_size_index],0.2)
		stretch_visual(sizes[now_size_index],0.2)
	else:
		# 变长
		now_size_index=min(now_size_index+1,sizes.size()-1)
		stretch_collision_shape(sizes[now_size_index],0.2)
		stretch_visual(sizes[now_size_index],0.2)

	
# 开火 发射
var can_fire:bool=true
var fire_cd:float=0.3
var veg_scene:=preload("uid://bwhsjyhw8qeci") # vegetable.tscn
func fire():
	if veg_scene and is_firing:
		var veg=veg_scene.instantiate() as Node2D
		veg.start(toward_direction)
		veg.global_position=collision_shape_2d.global_position
		veg.team_id=team_id
		# bullet.bullet_owner=bullet_owner
		get_tree().current_scene.add_child(veg,true)

		can_fire=false
		await get_tree().create_timer(fire_cd).timeout
		can_fire=true
