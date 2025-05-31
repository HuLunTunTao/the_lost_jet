extends Area2D

func _on_body_entered(body: Node2D) -> void:
	if body.get("got_fuel") is not Signal: return
	body.got_fuel.emit(30.0)
	queue_free()
