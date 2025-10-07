extends Control

@onready var server_adress_text_edit: TextEdit = $ServerAdressTextEdit
@onready var name_text_edit: TextEdit = $NameTextEdit
@onready var id_text_edit: TextEdit = $IdTextEdit




func _on_connect_button_pressed() -> void:
	var player_name=name_text_edit.text
	var player_id=id_text_edit.text
	
