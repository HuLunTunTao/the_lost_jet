extends CanvasLayer

signal level_up_choice(choice:String)
signal choose_done

@onready var hp:Control=$状态/hp
@onready var power:Control=$状态/power
@onready var engine:Control=$状态/engine

var choice_to_show="111"

func _ready():
	if choice_to_show[0]=="1":
		hp.visible=true
	else:
		hp.visible=false

	if choice_to_show[1]=="1":
		power.visible=true
	else:
		power.visible=false

	if choice_to_show[2]=="1":
		engine.visible=true
	else:
		engine.visible=false


func _process(delta):
	if visible:
		if Input.is_action_just_pressed("1") and choice_to_show[0]=="1":
			level_up_choice.emit("hp")
			choose_done.emit()
			
		elif Input.is_action_just_pressed("2") and choice_to_show[1]=="1":
			level_up_choice.emit("power")
			choose_done.emit()
			
		elif Input.is_action_just_pressed("3") and choice_to_show[2]=="1":
			level_up_choice.emit("engine")
			choose_done.emit()
		
