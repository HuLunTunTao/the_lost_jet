extends Control

@onready var waiting_label: Label = $CanvasLayer/WaitingLabel

func _ready() -> void:
	update_waiting_label()

func _process(delta):
	pass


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
	pass # Replace with function body.

func _on_choose_team_button_1_pressed() -> void:
	pass # Replace with function body.


