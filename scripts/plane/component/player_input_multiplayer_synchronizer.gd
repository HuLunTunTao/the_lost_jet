extends MultiplayerSynchronizer

var is_thrusting:bool
var is_player_firing:bool 
var toward_direction:Vector2=Vector2.ZERO

func _ready():
	joy_check()

func joy_check():
	print("连接的手柄：", Input.get_connected_joypads())
	for id in Input.get_connected_joypads():
		print("手柄ID:", id, " 名称:", Input.get_joy_name(id))

func _process(_delta: float) -> void:
	if is_multiplayer_authority():
		gather_input()

	var joy_id = 0  # 先用0，确认你的Global.joy_id是否有效之后再改
	for i in range(8): # Xbox 通常有0~7
		var val = Input.get_joy_axis(joy_id, i)
		if abs(val) > 0.05:
			print("Axis", i, "=", val)

func gather_input():

	if get_window().has_focus(): # 只有在窗口聚焦时执行
		var mouse_pos = get_parent().get_global_mouse_position()
		toward_direction = (mouse_pos - get_parent().position).normalized()
		if Input.is_action_pressed("move_forward"):
			is_thrusting=true
		else:
			is_thrusting=false
		if Input.is_action_just_pressed("fire"):
			is_player_firing=true
		else:
			is_player_firing=false

	var joy_id = Global.joy_id  # 读取全局保存的手柄ID
	# === 读取玩家ID ===

	var player_suffix = str(joy_id)  # 如 "0" / "1" / "2"
	
	# === 初始化状态 ===
	is_thrusting = false
	is_player_firing = false
	
	# === 手柄或键盘方向 ===
	var dir = Vector2.ZERO

	# 使用 InputMap 中的映射动作，例如 left_0、right_0
	if Input.is_action_pressed("left_" + player_suffix):
		dir.x -= 1
	if Input.is_action_pressed("right_" + player_suffix):
		dir.x += 1
	if Input.is_action_pressed("up_" + player_suffix):
		dir.y -= 1
	if Input.is_action_pressed("down_" + player_suffix):
		dir.y += 1

	if dir != Vector2.ZERO:
		toward_direction = dir.normalized()
		is_thrusting = true
	else:
		# 备用：键鼠输入逻辑
		var mouse_pos = get_parent().get_global_mouse_position()
		toward_direction = (mouse_pos - get_parent().position).normalized()
		is_thrusting = Input.is_action_pressed("move_forward")

	# === 发射逻辑（fire_0 / fire_1 或键盘 fire） ===
	if Input.is_action_pressed("fire_" + player_suffix) or Input.is_action_pressed("fire"):
		is_player_firing = true
	else:
		is_player_firing = false