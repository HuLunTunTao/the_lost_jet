extends Control


@onready var multiplayer_synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer



func _ready() -> void:
	update_waiting_label()

func _process(delta):
	pass



# 当前队伍
var _current_team_id:int=0 # 当前队伍ID
var team_id_to_name:Array[String]=["土豆队","番茄队"]
@onready var current_team_label: Label = $CanvasLayer/CurrentTeamLabel
var current_team_id:
	get: return _current_team_id
	set(value):
		_current_team_id=value
		current_team_label.text="当前队伍: %s"%team_id_to_name[_current_team_id]


# 左右队伍人数
@onready var left_team_member_num_label: Label = $CanvasLayer/LeftTeamMemberNumLabel
@onready var right_team_member_num_label: Label = $CanvasLayer/RightTeamMemberNumLabel
var _left_team_num := 0
var _right_team_num : int=0
var left_team_num:
	get: return _left_team_num
	set(value):
		if _left_team_num != value:
			print("left_team_num changed from %s to %s" % [_left_team_num, value])
			_left_team_num = value
			left_team_member_num_label.text="%02d"%_left_team_num
var right_team_num:
	get: return _right_team_num
	set(value):
		if _right_team_num != value:
			print("right_team_num changed from %s to %s" % [_right_team_num, value])
			_right_team_num = value
			right_team_member_num_label.text="%02d"%_right_team_num

# 当前人数 已准备人数
@onready var current_tnum_of_people_label: Label = $CanvasLayer/CurrentTNumOfPeopleLabel
var _current_tnum_of_people:int=0
var current_tnum_of_people:
	get: return _current_tnum_of_people
	set(value):
		_current_tnum_of_people=value
		current_tnum_of_people_label.text="当前房间人数: %d"%_current_tnum_of_people
		ready_label.text="已准备人数: %d/%d"%[_ready_num,_current_tnum_of_people]

# 准备
@onready var ready_label: Label = $CanvasLayer/ReadyLabel
var _ready_num:int=0
var ready_num:
	get: return _ready_num
	set(value):
		_ready_num=ready_num
		ready_label.text="已准备人数: %d/%d"%[_ready_num,_current_tnum_of_people]





# 一个没有实际意义的动画效果
@onready var waiting_label: Label = $CanvasLayer/WaitingLabel
func update_waiting_label():
	var texts:=["等待开始中","等待开始中.","等待开始中..","等待开始中...","等待开始中...."]
	var index:=0
	while true:
		waiting_label.text=texts[index]
		index=(index+1)%texts.size()
		await get_tree().create_timer(0.2).timeout



func _on_ready_button_pressed() -> void:
	pass # Replace with function body.

func _on_choose_team_button_0_pressed() -> void:
	# 选择左侧的0号队伍
	pass # Replace with function body.

func _on_choose_team_button_1_pressed() -> void:
	# 选择右侧的1号队伍
	pass # Replace with function body.


