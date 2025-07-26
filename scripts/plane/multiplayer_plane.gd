extends "res://scripts/plane/plane.gd"


@onready var player_input_multiplayer_synchronizer:MultiplayerSynchronizer=$PlayerInputMultiplayerSynchronizer



var camera:Camera2D

var owner_peer_id: int = -1
# var input_multiplayer_authority:int


func _ready() -> void:
	player_input_multiplayer_synchronizer.set_multiplayer_authority(input_multiplayer_authority)

	if input_multiplayer_authority==multiplayer.get_unique_id(): # 在本机上
		camera=Camera2D.new()
		add_child(camera)

	sprite.sprite_frames=sprite.sprite_frames.duplicate()
	if input_multiplayer_authority==multiplayer.get_unique_id(): # 在本机上
		camera=Camera2D.new()
		await get_tree().process_frame
		Global.hud.level_up_node.level_up_choice.connect(on_level_up_choice)



func _process(delta: float) -> void:
	

	if input_multiplayer_authority==multiplayer.get_unique_id(): #本机处理
		show_info()
		if Global.hud is PlaneHud:
			Global.hud.show_fuel(fuel_amount_max, fuel_amount, delta)
			Global.hud.set_speed(speed())
			Global.hud.set_fuel_value(fuel_amount)
			Global.hud.set_exp_value(exp_value)

			Global.hud.set_level(level)
			
			Global.hud.set_hp_level(hp_level)		
			Global.hud.set_power_level(power_level)		
			Global.hud.set_engine_level(engine_level)
	
	if is_multiplayer_authority(): # 服务器处理
		toward_direction=player_input_multiplayer_synchronizer.toward_direction
		is_player_firing=player_input_multiplayer_synchronizer.is_player_firing
		is_thrusting=player_input_multiplayer_synchronizer.is_thrusting
		if not is_game_over and is_game_started:
			toward_mouse(delta)
			weapon_fire()
			move(delta) 
			damp(delta)
			
func _on_area_2d_body_entered(body: Node2D) -> void:
	if multiplayer.get_unique_id()==1:
		super._on_area_2d_body_entered(body)
