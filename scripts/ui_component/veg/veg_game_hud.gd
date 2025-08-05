extends Control

@onready var time_label: Label = $CanvasLayer/TimeLabel
@onready var score_label: Label = $CanvasLayer/ScoreLabel
@onready var team_label: Label = $CanvasLayer/TeamLabel

func set_time(seconds:int):
	var mins=int(seconds/60.0)
	var secs=seconds%60
	time_label.text="剩余时间  %02d:%02d"%[mins,secs]

func set_score(team_left_score:int,team_right_score:int):
	score_label.text="得分 土豆 %02d : 番茄 %02d"%[team_left_score,team_right_score]

func set_team(team_name:String):
	team_label.text="当前队伍\n%s队"%team_name