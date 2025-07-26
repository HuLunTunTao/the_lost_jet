class_name PlaneHud

extends Control

@onready var ui_fuel_bar:=$CanvasLayer/剩余燃料
@onready var level_up_node:=$LevelUp

var level_up_choice_list:Array[String]=[]

func _ready() -> void:
	ui_fuel_bar.value=ui_fuel_bar.max_value
	level_up_node.visible=false
	
	
func show_fuel(fuel_amount_max:float,fuel_amount:float,delta : float)->void:
	ui_fuel_bar.max_value=fuel_amount_max

	ui_fuel_bar.value=lerp(fuel_amount,ui_fuel_bar.value,delta*5) # 必须确保fuel_amount和ui_fuel_bar.value的顺序 否则初始ui_fuel_bar.value会卡在195

	$"CanvasLayer/剩余燃料/Label".text="剩余燃料: "+str(int(100*fuel_amount/ui_fuel_bar.max_value))+"%"
	if fuel_amount<=0:
		ui_fuel_bar.value=0 #修复有时上面的燃料进度条不能显示0的bug

func set_fuel_value(value:float)->void:
	ui_fuel_bar.value=min(ui_fuel_bar.max_value,value)

func set_speed(speed)->void:
	# $"CanvasLayer/当前速度".text="当前速率: "+str(int(speed()))
	$"CanvasLayer/当前速度".text="当前速率: "+str(int(speed))

func set_exp_value(exp_value)->void:
	$"CanvasLayer/当前经验".text="当前经验: "+str(int(exp_value))

func set_level(level:int):
	$"CanvasLayer/状态/level".text="lv%s"%str(level)

func set_hp_level(level:int):
	$"CanvasLayer/状态/hp/level".text=str(level)

func set_power_level(level:int):
	$"CanvasLayer/状态/power/level".text=str(level)

func set_engine_level(level:int):
	$"CanvasLayer/状态/engine/level".text=str(level)

var is_dealing_level_up:bool=false
func on_level_up():
	if is_dealing_level_up:return
	is_dealing_level_up=true
	while level_up_choice_list.size()>0:
		level_up_node.choice_to_show=level_up_choice_list.pop_front()
		level_up_node.visible=true
		await level_up_node.choose_done
		level_up_node.visible=false
	is_dealing_level_up=false
