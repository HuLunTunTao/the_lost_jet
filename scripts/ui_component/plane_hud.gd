class_name PlaneHud

extends Control

@onready var ui_fuel_bar:=$CanvasLayer/剩余燃料ProgressBar
@onready var level_up_node:=$LevelUp
@onready var fuel_and_hp_progress_bar:ColorRect=$CanvasLayer/FuelAndHpProgressBar

var progress_bar_fuel_max:float
# var progress_bar_fuel_value:float
var progress_bar_hp_max:float
# var progress_bar_hp_value:float

func set_progress_bar_value(type:String,value:float):
	if type=="fuel":
		fuel_and_hp_progress_bar.material.set("shader_parameter/left_ratio",value/progress_bar_fuel_max)
	elif type=="hp":
		fuel_and_hp_progress_bar.material.set("shader_parameter/right_ratio",value/progress_bar_hp_max)

func get_progress_bar_progress(type:String):
	if type=="fuel":
		return fuel_and_hp_progress_bar.material.get_shader_parameter("left_ratio")
	elif type=="hp":
		return fuel_and_hp_progress_bar.material.get_shader_parameter("right_ratio")


var level_to_upgrade:int=0 # 可以进行升级的次数

func _ready() -> void:
	ui_fuel_bar.value=ui_fuel_bar.max_value
	level_up_node.visible=false
	
	
func show_fuel(fuel_amount_max:float,fuel_amount:float,delta : float)->void:
	# ui_fuel_bar.max_value=fuel_amount_max

	# ui_fuel_bar.value=lerp(fuel_amount,ui_fuel_bar.value,delta*5) # 必须确保fuel_amount和ui_fuel_bar.value的顺序 否则初始ui_fuel_bar.value会卡在195

	progress_bar_fuel_max=fuel_amount_max
	set_progress_bar_value("fuel",lerp(get_progress_bar_progress("fuel")*progress_bar_fuel_max,fuel_amount,delta*5))

	$"CanvasLayer/剩余燃料".text="剩余燃料: "+str(int(100*fuel_amount/ui_fuel_bar.max_value))+"%"
	# if fuel_amount<=0:
	# 	ui_fuel_bar.value=0 #修复有时上面的燃料进度条不能显示0的bug

func show_hp(hp_amount_max:float,hp_amount:float,delta : float)->void:

	progress_bar_hp_max=hp_amount_max
	set_progress_bar_value("hp",lerp(get_progress_bar_progress("hp")*progress_bar_hp_max,hp_amount,delta*5))

	$CanvasLayer/当前HP.text="HP: "+str(int(hp_amount))+"/"+str(int(hp_amount_max))
	if hp_amount<=0:
		set_progress_bar_value("hp",0)

func set_fuel_value(value:float)->void:
	# ui_fuel_bar.value=min(ui_fuel_bar.max_value,value)
	set_progress_bar_value("fuel",min(progress_bar_fuel_max,value))

func set_hp_value(value:float)->void:

	set_progress_bar_value("hp",min(progress_bar_hp_max,value))

func set_speed(speed)->void:
	# $"CanvasLayer/当前速度".text="当前速率: "+str(int(speed()))
	$"CanvasLayer/当前速度".text="当前速率: "+str(int(speed))

func set_exp_value(exp_value)->void:
	$"CanvasLayer/当前经验".text="当前经验: "+str(int(exp_value))

func set_level(level:int):
	$"CanvasLayer/状态/Level/level".text="lv%s"%str(level)

func set_hp_level(level:int):
	$"CanvasLayer/状态/Level/hp/level".text=str(level)

func set_power_level(level:int):
	$"CanvasLayer/状态/Level/power/level".text=str(level)

func set_engine_level(level:int):
	$"CanvasLayer/状态/Level/engine/level".text=str(level)

var is_dealing_level_up:bool=false
func on_level_up(the_upgrading_plane:plane):
	if is_dealing_level_up:return
	is_dealing_level_up=true
	while level_to_upgrade>0:
		await get_tree().create_timer(0.1).timeout # 延迟0.1s 避免数据竞争 主要是飞机的细化等级升级等待choose_done 往往会在飞机处理完升级前 已经读了之前的旧值 类似脏读
		# 同时也为了更好的视觉效果 点击升级后 消失0.1s 以让玩家得到反馈

		level_to_upgrade-=1

		var choice_to_show=[true,true,true]
		if the_upgrading_plane.hp_level>=5:choice_to_show[0]=false
		if the_upgrading_plane.power_level>=5:choice_to_show[1]=false
		if the_upgrading_plane.engine_level>=5:choice_to_show[2]=false

		level_up_node.choice_to_show=choice_to_show
		level_up_node.visible=true
		level_up_node.reset()

		await level_up_node.choose_done
		level_up_node.visible=false
	is_dealing_level_up=false
