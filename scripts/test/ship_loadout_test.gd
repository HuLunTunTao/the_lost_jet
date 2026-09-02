extends Ground


func _ready() -> void:
	super._ready()
	var player := get_player_ship()
	if player == null:
		return
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.make_current()
