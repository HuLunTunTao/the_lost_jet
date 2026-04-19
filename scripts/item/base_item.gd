class_name item extends CharacterBody2D


func _ready():
	if not multiplayer.is_server(): # 非服务器不跑物理
		process_mode=PROCESS_MODE_DISABLED


func _process(delta):
	if multiplayer.is_server():
		server_process(delta)
	local_process(delta)

func server_process(_delta:float):pass

func local_process(_delta:float):pass

func player_touch(_body:CharacterBody2D):pass