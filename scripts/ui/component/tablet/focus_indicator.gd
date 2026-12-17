extends Control


func _process(_delta: float) -> void:
	var target := get_viewport().gui_get_focus_owner()
	visible = InputPrompt.last_device == InputPrompt.Device.JOY and target != null and target.is_visible_in_tree()
	if visible:
		global_position = target.global_position - Vector2(3, 3)
		size = target.size + Vector2(6, 6)
		queue_redraw()


func _draw() -> void:
	for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
		var p: Vector2 = size * corner
		var d: Vector2 = (Vector2.ONE - 2 * corner) * 13
		draw_polyline(PackedVector2Array([p + Vector2(d.x, 0), p, p + Vector2(0, d.y)]), Color("#ffe9bb"), 4)
