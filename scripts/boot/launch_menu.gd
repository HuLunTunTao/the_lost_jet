extends Control

const ServerBootstrap: GDScript = preload("res://scripts/net/server_bootstrap.gd")

@onready var server_button: Button = $VBoxContainer/ServerButton
@onready var client_button: Button = $VBoxContainer/ClientButton
@onready var singleplayer_button: Button = $VBoxContainer/SingleplayerButton
@onready var hint_label: Label = $VBoxContainer/HintLabel


func _ready() -> void:
	server_button.pressed.connect(_on_server_pressed)
	client_button.pressed.connect(_on_client_pressed)
	singleplayer_button.pressed.connect(_on_singleplayer_pressed)
	hint_label.text = ""


func _on_server_pressed() -> void:
	GameLog.info("launch", "starting server from menu (windowed)")
	# ServerBootstrap.start will change_scene to server_root.tscn which destroys this menu.
	ServerBootstrap.start(ServerBootstrap.DEFAULT_PORT, false)


func _on_client_pressed() -> void:
	GameLog.info("launch", "entering client login page")
	SceneManager.change_scene("multiplayer_login_page")


func _on_singleplayer_pressed() -> void:
	GameLog.info("launch", "entering singleplayer start_page")
	SceneManager.change_scene("start_page")
