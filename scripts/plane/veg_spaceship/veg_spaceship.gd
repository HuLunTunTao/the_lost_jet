extends Node2D

var input_multiplayer_authority:int


# 运动控制变量，同步自多人同步器
var roat:int=0
var orbit_trans:int=0

@onready var veg_spaceship_input_multiplayer_synchronizer:MultiplayerSynchronizer=$VegSpaceshipInputMultiplayerSynchronizer
@onready var spaceship:Node2D=$Spaceship

var orbital_radius:Array[float]=[120,160,200,240,280,320]
var now_orbit_index:int=0

func _ready():
	# veg_spaceship_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)
	spaceship.position.x=orbital_radius[now_orbit_index]
	# print("%s input_multiplayer_authority=%s"%[name , input_multiplayer_authority])

	


func server_process(delta:float):
	synchronize_input()
	move(delta)
	damp(delta)
	

func local_process(delta:float):
	pass

func _process(delta:float):

	if is_multiplayer_authority():
		server_process(delta)
	local_process(delta)
	

func synchronize_input():
	
	roat=veg_spaceship_input_multiplayer_synchronizer.roat
	orbit_trans=veg_spaceship_input_multiplayer_synchronizer.orbit_trans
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
