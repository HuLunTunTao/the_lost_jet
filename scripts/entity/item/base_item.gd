class_name Item extends CharacterBody2D


func _ready():
	if multiplayer.get_unique_id()!=1: # 非主机时 不处理物理
		process_mode=PROCESS_MODE_DISABLED
	

func _process(delta):
	if multiplayer.get_unique_id()==1:
		server_process(delta)
	local_process(delta)

func server_process(_delta:float):pass

func local_process(_delta:float):pass

func player_touch(_body:CharacterBody2D):pass