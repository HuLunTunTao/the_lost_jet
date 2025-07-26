class_name plane extends CharacterBody2D

signal got_fuel(size: float)

@onready var sprite: AnimatedSprite2D = $RotationNode/AnimatedSprite2D
@onready var rotation_node: Node2D = $RotationNode


@export var explosion: PackedScene
@export var weapon:Node2D




@export var jet_sound: AudioStreamPlayer
@export var shut_sound: AudioStreamPlayer

var rotation_speed: float = 10.0 # 转向速度

var input_multiplayer_authority:int=1


# 飞行
var propulsion_acceleration: float = 100 # 推进的加速度
@export var fuel_amount_max: float = 100 # 最大燃油总量
@onready var fuel_amount: float = fuel_amount_max # 燃油总量
var fuel_usage_rate: float = 2 # 每秒消耗量
var zeta: float = 25 # 飞行中的阻尼的加速度


# 游戏
var is_game_started: bool = false
var is_game_over: bool = false


# 经验和等级
var level:int=0
# var level_exp:Array[int]=[0,30, 50, 80, 120, 160, 200, 250, 300, 360, 420, 500, 600, 700, 850, 1000] #等级升级所需经验值 level_exp[i]表示从i-1升级到i所需经验值
var level_exp:Array[int]=[0,10, 10,10,10,10,10,10,10,10,10,10,10,10,10,10]
var level_total_exp:Array[int]=[0,30, 80, 160, 280, 440, 640, 890, 1190, 1550, 1970, 2470, 3070, 3770, 4620, 5620] # 等级累计经验值 level_total_exp[i]表示到i级时总共的经验值

var exp_value:int=0 # 累计总经验值
var exp_value_left:int=0 #升级后消耗剩余的经验值

var hp_level:int=0
var power_level:int=0
var engine_level:int=0

# HP
var hp:int
var hp_max:int

# 


func _ready() -> void:
	var camera=Camera2D.new()
	add_child(camera)

	await get_tree().process_frame
	Global.hud.level_up_node.level_up_choice.connect(on_level_up_choice)

var toward_direction:Vector2=Vector2.ZERO
var is_thrusting:bool=false
# var move_direction:Vector2=Vector2.ZERO

var is_player_firing:bool=false #玩家是否在按下开火键
func handle_input()->void:

	if get_window().has_focus(): # 只有在窗口聚焦时
		#实现指向鼠标
		#获取鼠标位置
		var mouse_position = get_global_mouse_position()
		#计算相对位置
		var direction = mouse_position - global_position
		toward_direction=direction.normalized()

		if Input.is_action_pressed("move_forward"):
			is_thrusting=true
		else:
			is_thrusting=false

		if Input.is_action_just_pressed("fire"):
			is_player_firing=true
		else:
			is_player_firing=false
	
	


func _process(delta: float) -> void:
	show_info()
	handle_input()
	if Global.hud is PlaneHud:
		Global.hud.show_fuel(fuel_amount_max, fuel_amount, delta)
		Global.hud.set_speed(speed())

		
		Global.hud.set_fuel_value(fuel_amount)
	
	if not is_game_over and is_game_started:
		toward_mouse(delta)
		weapon_fire()
		move(delta) 
		damp(delta) 

	
func game_over() -> void:
	if is_game_over == false:
		is_game_over = true
		
		#停止音频
		jet_sound.stop()
		shut_sound.stop()
		
		#隐藏飞机精灵
		sprite.visible = false
		
		#产生爆炸效果
		var explosion_effect_node = explosion.instantiate()
		explosion_effect_node.position = position
		get_tree().current_scene.add_child(explosion_effect_node)
		await get_tree().create_timer(0.6).timeout
		explosion_effect_node.queue_free()

		
#实现指向鼠标
func toward_mouse(delta: float) -> void:

	var angle = toward_direction.angle()
	var max_step = rotation_speed * delta
	var delta_angle = wrapf(angle - rotation_node.rotation, -PI, PI)
	rotation_node.rotation += clamp(delta_angle, -max_step, max_step)
	

#用于控制一次停止后，只发出一次熄火声音
var has_shut_sound_played: bool = true

#实现移动
func move(delta: float) -> void:
	#print(velocity.length())
	if is_thrusting and fuel_amount > 0:
		#print("moveing")
		# sprite.play("moving")
		sprite.frame = 1
		fuel_amount -= fuel_usage_rate * delta

		# var mouse_pos = get_global_mouse_position()
		# var direction = (mouse_pos - position).normalized()

		velocity += toward_direction * propulsion_acceleration * delta
		
		has_shut_sound_played = false
		if not jet_sound.playing:
			jet_sound.play()
		if shut_sound.playing:
			shut_sound.stop()
	else:
		# sprite.play("idle")
		sprite.frame = 0
		if jet_sound.playing:
			jet_sound.stop()
		
		if not shut_sound.playing and not has_shut_sound_played:
			shut_sound.play()
			has_shut_sound_played = true
	
	move_and_slide()
	
	if fuel_amount < 0: # 为了避免燃料出现负值
		fuel_amount = 0
		

#阻尼效果
func damp(delta: float) -> void:
	if velocity.length() > 0:
		velocity -= velocity.normalized() * zeta * delta

#显示位置和剩余燃油量
func show_info() -> void:
	var label = $Label
	var pos_str = str(Vector2i(position))
	var fuel_str = str(fuel_amount)
	label.text = pos_str + '\n' + fuel_str
	label.rotation = - rotation


func weapon_fire():
	if weapon!=null and is_player_firing:
		weapon.weapon_fire(Vector2.from_angle(rotation_node.rotation))

func speed() -> float: # 获取速率的函数
	return velocity.length()


func _on_area_2d_body_entered(body: Node2D) -> void:

	if body is item:
		body.player_touch(self)


func add_exp_value(size:int): # 在server上执行
	exp_value+=size
	exp_value_left+=size

	# on_exp_value_add.rpc_id(input_multiplayer_authority) # client更新经验显示

	# 如果可以升级
	if level+1<level_exp.size() and exp_value_left>=level_exp[level+1]: 
		exp_value_left-=level_exp[level+1]
		level+=1
		# print("level up input_multiplayer_authority%s"%str(input_multiplayer_authority))
		on_level_up.rpc_id(input_multiplayer_authority) # 在client上获取升级方向
		

# @rpc("authority","call_local","reliable")
# func on_exp_value_add():
# 	Global.hud.set_exp_value(exp_value)

var level_up_node_list:Array=[]
var now_level_up_node=null

# server 远程调用在 client上的
@rpc("authority","call_local","reliable")
func on_level_up():
	Global.hud.set_level(level)
	Global.hud.level_up_choice_list.append(choice_to_show)
	Global.hud.on_level_up()
	


var choice_to_show:String="111"

# 在client上执行
func on_level_up_choice(choice:String):
	print("on_level_up_choice %s %s %s"%[str(multiplayer.get_unique_id()),name,choice])
	server_process_level_update.rpc_id(1,choice) #在主机上调用

	


	# match choice:
	# 	"hp":
	# 		hp_level+=1
	# 		Global.hud.set_hp_level(hp_level)
	# 		if hp_level>=5:
	# 			choice_to_show[0]="0"
	# 	"power":
	# 		power_level+=1
	# 		Global.hud.set_power_level(power_level)
	# 		if power_level>=5:
	# 			choice_to_show[1]="0"
	# 	"engine":
	# 		engine_level+=1
	# 		Global.hud.set_engine_level(engine_level)

	# 		if engine_level>=5:
	# 			choice_to_show[2]="0"

	# 		if input_multiplayer_authority==multiplayer.get_unique_id():
				
	# 			if engine_level==2:
	# 				sprite.animation="jet2"
	# 			elif engine_level==3:
	# 				sprite.animation="jet3"
	# 			elif engine_level==4:
	# 				sprite.animation="jet4"

# server上运行
@rpc("any_peer","call_local","reliable")
func server_process_level_update(choice):
	match choice:
		"hp":
			hp_level+=1
			
			if hp_level>=5:
				choice_to_show[0]="0"
		"power":
			power_level+=1
			
			if power_level>=5:
				choice_to_show[1]="0"
		"engine":
			engine_level+=1
			
			print("engine_level+=1")

			if engine_level>=5:
				choice_to_show[2]="0"
				
			if engine_level==2:
				sprite.animation="jet2"
			elif engine_level==3:
				sprite.animation="jet3"
			elif engine_level==4:
				sprite.animation="jet4"
	# 要求自己和所有client上更新
	# update_choice_level.rpc()


@rpc("authority","call_local","reliable")
func update_choice_level(choice:String):
	match choice:
		"hp":
			Global.hud.set_hp_level(hp_level)
		"power":
			Global.hud.set_power_level(power_level)
		"engine":
			Global.hud.set_engine_level(engine_level)

func add_fuel_value(size:int):
	fuel_amount= min(fuel_amount_max, fuel_amount + size)
